import Combine
import Foundation

enum EnhancementOffer {
  case hidden
  case checking
  case available
}

/// The draft of one document in one window.
///
/// Create a session to keep a draft while its panel goes away, for example during navigation. Store
/// it above the views that change, and use a separate session for each document and window.
///
/// ```swift
/// @StateObject private var session = VoiceComposerSession()
/// ```
///
/// One panel shows a session at a time. A new panel takes the session over from the previous one.
/// Recording and playback stop when the panel leaves the screen, and never resume on their own.
///
/// The draft lives in memory and in temporary files, so it doesn't survive a relaunch. Use the
/// session on the main actor.
@MainActor
public final class VoiceComposerSession: @MainActor ObservableObject {
  /// Tells SwiftUI that ``phase`` or ``hasDraft`` has changed.
  ///
  /// Despite its name, it sends shortly after the change, when both properties have their new
  /// values.
  public let objectWillChange = ObservableObjectPublisher()

  /// What the composer is doing now. A new session is ``VoiceComposerPhase/idle``.
  @Published public private(set) var phase: VoiceComposerPhase = .idle

  /// Whether there is something to keep: typed text, a recording or a take that is starting.
  ///
  /// It becomes `false` after your app accepts the draft or the user discards it.
  @Published public private(set) var hasDraft = false

  private(set) var state = ComposerState()
  private(set) weak var observer: (any ComposerObserver)?
  let media: any ComposerMedia
  private let defaults: UserDefaults?
  private var enhancement: Task<Void, Never>?
  private var processingEvents = false
  private var pending: [ComposerEvent] = []

  /// Without `defaults` nothing is remembered, and every session explains itself again.
  init(media: any ComposerMedia, defaults: UserDefaults? = nil) {
    self.media = media
    self.defaults = defaults
    media.emit = { [weak self] in self?.send($0) }
  }

  /// Stops recording and keeps the draft.
  ///
  /// If the first take is still starting, this cancels it and leaves no draft. It does nothing when
  /// the composer isn't recording, and it doesn't stop playback.
  public func pause() {
    send(.action(.capture(.pause)))
  }

  /// Deletes the draft, including its text and recording.
  ///
  /// This also stops recording and playback. It does nothing while a draft is being submitted.
  ///
  /// A panel on screen clears its text binding too. If the document isn't on screen, clear the
  /// binding yourself, or the text comes back with the panel. Text that your app set during the
  /// draft replaces it.
  public func discard() {
    send(.action(.discard))
  }

  /// Stops recording and playback so that your app can use audio.
  ///
  /// The draft stays, and the panel reports `VoiceComposerError.audioAccessDenied` for an active
  /// operation. A grant from `AudioSessionManagement.manual(_:)` is released shortly after this
  /// method returns, so wait for its release function before you reuse the session.
  ///
  /// This doesn't block later requests. The user can start the next operation at once.
  public func revokeAudioAccess() {
    media.revokeAccess()
    pause()
  }

  func interruptCapture() {
    media.interruptCapture()
    if state.stage == .recording {
      pause()
    }
  }

  var enhancementOffer: EnhancementOffer {
    guard state.canEnhance else {
      return .hidden
    }

    if state.stage == .editing, media.proofreading?.isChecking == true {
      return .checking
    }

    guard let configuration = enhancementConfiguration,
      media.supportsEnhancement(configuration)
    else {
      return .hidden
    }

    return .available
  }

  private var enhancementConfiguration: VoiceComposerConfiguration? {
    guard let proofreading = media.proofreading else {
      return state.enhancementConfiguration
    }

    return proofreading.configuration(for: state)
  }

  func attach(_ panel: any ComposerObserver, configuration: VoiceComposerConfiguration) {
    if let observer, observer !== panel {
      detach(observer)
    }

    observer = panel
    send(.configure(configuration))
  }

  func detach(_ panel: any ComposerObserver) {
    guard observer === panel else {
      return
    }

    panel.relinquishPanel()
    observer = nil
    send(.action(.detach))
  }

  func send(_ event: ComposerEvent) {
    // Callbacks can synchronously change the binding or detach the panel.
    // Finish this transition and its effects before applying reentrant events.
    pending.append(event)
    guard !processingEvents else {
      return
    }

    processingEvents = true
    defer { processingEvents = false }
    while !pending.isEmpty {
      refreshExplanation()
      let next = pending.removeFirst()
      if case .action(.editor(.enhance)) = next, enhancementConfiguration == nil {
        continue
      }

      var effects = state.transition(next)
      // Freeze the timestamp before a panel redraw can move the recording boundary.
      if case .pause? = effects.first {
        perform(effects.removeFirst())
      }

      publish()
      for effect in effects {
        perform(effect)
      }
    }
  }
}

// MARK: - Effects

extension VoiceComposerSession {
  private func publish() {
    if phase != state.phase || hasDraft != state.hasDraft {
      // SwiftUI can dismantle a representable in the middle of a view update.
      // Stop audio synchronously, then invalidate the observing views on the next turn.
      Task { @MainActor [weak self] in
        self?.objectWillChange.send()
      }
    }

    if phase != state.phase {
      phase = state.phase
    }

    if hasDraft != state.hasDraft {
      hasDraft = state.hasDraft
    }

    media.proofreading?.update(observer == nil ? nil : state) { [weak self] in
      self?.observer?.render()
    }

    observer?.render()
    rememberExplanation()
  }

  /// One explanation is enough for a person, but it stays for the whole visit to the editor.
  private func refreshExplanation() {
    if state.stage != .editing {
      state.explainsEditing = defaults?.bool(forKey: Self.explanationKey) != true
    }
  }

  private func rememberExplanation() {
    if observer != nil && state.status == .warning {
      defaults?.set(true, forKey: Self.explanationKey)
    }
  }

  private static let explanationKey = "VoiceComposer.explainedEditing"

  private func perform(_ effect: ComposerEffect) {
    switch effect {
    case .start(let id):
      start(id: id)
      reportDelay(of: id)
    case .cancelStart, .pause:
      media.pause()
    case .discardAudio:
      media.discard()
    case .stopPlayback:
      media.stopPlayback()
    case .play(let id, let position):
      media.play(id: id, from: position, management: state.configuration.audioSessionManagement)
    case .enhance(let id, let text):
      improve(id: id, text: text)
    case .cancelEnhancement:
      enhancement?.cancel()
      enhancement = nil
    case .submit(let id, let text, let handler):
      submit(id: id, text: text, handler: handler)
    case .notifyText(let text):
      observer?.textDidChange(text)
    case .report(let error):
      observer?.report(error)
    }
  }

  private func start(id: UUID) {
    var configuration = state.configuration
    if !state.allowsText {
      configuration.submissionMode = .audioOnly
    } else if !state.allowsAudio {
      configuration.submissionMode = .textOnly
    }

    media.start(id: id, configuration: configuration)
  }

  /// A quick start goes straight to the recording, with no step in between to flash by.
  private func reportDelay(of id: UUID) {
    Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(500))
      self?.send(.action(.capture(.delayed(attempt: id))))
    }
  }

  private func improve(id: UUID, text: String) {
    guard let configuration = enhancementConfiguration else {
      send(.action(.editor(.cancelEnhancement)))
      return
    }

    enhancement?.cancel()
    enhancement = Task { [weak self, media] in
      let result = try? await media.improve(text, configuration: configuration)
      guard !Task.isCancelled else {
        return
      }

      self?.send(.action(.editor(.enhanced(id: id, text: result))))
      guard self?.state.editor.unchangedRequest == id else {
        return
      }

      try? await Task.sleep(for: .seconds(2))
      if !Task.isCancelled {
        self?.send(.action(.editor(.dismissNoChanges(id: id))))
      }
    }
  }

  private func submit(
    id: UUID,
    text: String?,
    handler: @escaping SubmissionHandler
  ) {
    // Retain this session and the original receiver even if the user changes documents.
    Task {
      let result: SubmissionResult
      if let text {
        result = await deliver(.text(text), to: handler)
      } else {
        result = await exportAndDeliver(to: handler)
      }

      send(.submitted(id: id, result: result))
    }
  }

  private func exportAndDeliver(to handler: SubmissionHandler) async -> SubmissionResult {
    do {
      let lease = try await media.export()
      defer { withExtendedLifetime(lease) {} }
      return await deliver(.audio(lease.recording), to: handler)
    } catch {
      return .exportFailed
    }
  }

  private func deliver(
    _ output: VoiceComposerOutput,
    to handler: SubmissionHandler
  ) async -> SubmissionResult {
    do {
      try await handler(output)
      return .accepted
    } catch {
      return .rejected
    }
  }
}
