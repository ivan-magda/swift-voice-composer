import Combine
import Foundation

/// One microphone take at a time, using your app's editor.
///
/// Choose a model with ``DictationModel/availability(for:)``. Each update replaces the entire
/// dictated part of the text. Keep the rest of the draft in your app. When changing drafts,
/// cancel both your model lookup task and this session.
@MainActor
public final class DictationSession: @MainActor ObservableObject {
  /// Why capture ended after all accepted audio was successfully transcribed.
  #if hasAttribute(nonexhaustive)
    @nonexhaustive
  #endif
  public enum EndReason: Sendable, Equatable {
    /// The app called ``DictationSession/stop()``.
    case stopped
    /// Capture reached the configured duration.
    case durationLimit
    /// The system interrupted capture. The microphone won't restart automatically.
    case interrupted
  }

  /// A snapshot of one take. The text can change or shrink until the take finishes.
  public enum State: Sendable, Equatable {
    /// No active take or retained result.
    case idle
    /// Checking the model, obtaining permission or waiting for the first samples.
    case preparing
    /// The microphone is capturing audio.
    case listening(String)
    /// The microphone has stopped accepting input. The recognizer may revise the text.
    case finishing(String)
    /// The complete take. Silence produces an empty string.
    case finished(String, reason: EndReason)
    /// The words received so far may be incomplete.
    case failed(DictationError, partialText: String)
  }

  /// The current take. Observe this property in SwiftUI or subscribe to `$state`.
  @Published public private(set) var state: State = .idle

  /// The language identified by the recognizer for the finished take. Cleared on cancel
  /// or a new start. Engines without language detection leave this value nil.
  public private(set) var detectedLocale: Locale?

  private let capture: any DictationCapture
  private let prepare: @MainActor (DictationModel) async throws -> SpeechPipeline
  private let maximumDuration: TimeInterval
  private let management: AudioSessionManagement
  private var attempt: UUID?
  private var starting: Task<Void, Never>?
  private var recognition: RecognitionAttempt?
  private var captureResult: Result<EndReason, DictationError>?
  private var pending: [() -> Void] = []
  private var processing = false

  /// Creates a reusable session without opening the microphone or requesting a download.
  ///
  /// - Parameters:
  ///   - maximumDuration: Maximum seconds of audio per take. The recognizer may stop earlier.
  ///   - audioSessionManagement: How to obtain audio access for each take.
  public convenience init(
    maximumDuration: TimeInterval = 300,
    audioSessionManagement: AudioSessionManagement = .automatic
  ) {
    self.init(
      maximumDuration: maximumDuration,
      management: audioSessionManagement,
      capture: MicrophoneCapture(),
      prepare: { try await $0.prepare() }
    )
  }

  init(
    maximumDuration: TimeInterval = 300,
    management: AudioSessionManagement = .automatic,
    capture: any DictationCapture,
    prepare: @escaping @MainActor (DictationModel) async throws -> SpeechPipeline
  ) {
    self.maximumDuration = maximumDuration
    self.management = management
    self.capture = capture
    self.prepare = prepare
  }

  isolated deinit {
    reset()
  }

  /// Starts a new take using the selected on-device model. Never installs assets.
  ///
  /// A start during preparation, listening or finalization is ignored. Failures, including
  /// permission denial and missing assets, appear in ``state-swift.property``.
  public func start(using model: DictationModel) {
    perform {
      guard self.attempt == nil else {
        return
      }

      self.begin(model)
    }
  }

  /// Stops accepting audio and waits for the last words in ``State/finishing(_:)``.
  /// During preparation this cancels the start. Repeated stops have no effect.
  public func stop() {
    perform {
      switch self.state {
      case .preparing:
        self.reset()
        self.state = .idle
      case .listening(let text):
        self.capture.pause()
        self.state = .finishing(text)
      default:
        break
      }
    }
  }

  /// Stops immediately and forgets the take. Late callbacks cannot change the next take.
  public func cancel() {
    perform {
      guard self.state != .idle else {
        return
      }

      self.reset()
      self.detectedLocale = nil
      self.state = .idle
    }
  }
}

// MARK: - Lifetime

extension DictationSession {
  /// A subscriber can synchronously stop or restart during @Published's willSet.
  private func perform(_ action: @escaping () -> Void) {
    pending.append(action)
    guard !processing else {
      return
    }

    processing = true
    defer { processing = false }
    while !pending.isEmpty {
      pending.removeFirst()()
    }
  }

  private func reset() {
    attempt = nil
    starting?.cancel()
    starting = nil
    capture.discard()
    recognition?.cancel()
    recognition = nil
    captureResult = nil
  }

  private func begin(_ model: DictationModel) {
    let id = UUID()
    attempt = id
    detectedLocale = nil
    state = .preparing

    do {
      try capture.reserveInput { [weak self] in
        self?.fail(.recordingInterrupted, id: id)
      }
    } catch {
      fail(DictationError(captureError: error), id: id)
      return
    }

    starting = Task { [weak self, prepare, capture, maximumDuration, management] in
      let speech: SpeechPipeline
      do {
        try Task.checkCancellation()
        speech = try await prepare(model)
      } catch {
        self?.fail(DictationError(speechError: error), id: id)
        return
      }

      guard self?.attempt == id, !Task.isCancelled else {
        speech.cancel()
        return
      }

      // Observe failures even while a manual grant or microphone permission is pending.
      self?.recognition = RecognitionAttempt(speech: speech) { [weak self] update in
        self?.receive(update, id: id)
      }

      do {
        try await capture.start(
          maximumDuration: maximumDuration,
          management: management,
          onSamples: { speech.append($0) },
          onEvent: { [weak self] event in
            self?.receive(event, id: id)
          }
        )

        self?.didStart(id: id)
      } catch {
        self?.fail(DictationError(captureError: error), id: id)
      }
    }
  }

  private func didStart(id: UUID) {
    perform {
      guard self.attempt == id, self.state == .preparing else {
        return
      }

      self.starting = nil
      self.state = .listening("")
    }
  }
}

// MARK: - Capture and recognition

extension DictationSession {
  private var text: String {
    switch state {
    case .listening(let text), .finishing(let text):
      return text
    default:
      return ""
    }
  }

  private func fail(_ error: DictationError, id: UUID) {
    perform {
      if self.attempt == id {
        self.finish(.failed(error, partialText: self.text))
      }
    }
  }

  private func finish(_ result: State) {
    reset()
    state = result
  }

  private func receive(_ event: AudioEvent, id: UUID) {
    guard case .stopped(let duration, let complete, let error) = event else {
      return
    }

    perform {
      guard self.attempt == id, self.captureResult == nil else {
        return
      }

      switch (complete, error) {
      case (true, nil):
        self.captureResult = .success(.stopped)
      case (true, .recordingLimitReached):
        self.captureResult = .success(.durationLimit)
      case (true, .recordingInterrupted):
        self.captureResult = .success(.interrupted)
      default:
        let failure = DictationError(captureError: error ?? .recordingFailed)
        guard duration > 0 else {
          self.finish(.failed(failure, partialText: self.text))
          return
        }

        // A gap in the audio doesn't invalidate the words still in the recognizer.
        self.captureResult = .failure(failure)
      }

      // Only the capture completion guarantees delivery of the resampler's final frames.
      self.recognition?.finish()
      if case .listening(let text) = self.state {
        self.state = .finishing(text)
      }
    }
  }

  private func receive(_ update: RecognitionUpdate, id: UUID) {
    perform {
      guard self.attempt == id else {
        return
      }

      switch update {
      case .ready, .downloadingModel:
        break
      case .partial(let text):
        if case .finishing = self.state {
          self.state = .finishing(text)
        } else if case .listening = self.state {
          self.state = .listening(text)
        }
      case .final(let text, let locale):
        self.finishRecognition(text, detectedLocale: locale)
      case .failed(let text, let error):
        self.finishRecognition(text, error: error)
      case .timedOut:
        self.finishRecognition(self.text, error: .recognitionTimedOut)
      }
    }
  }

  private func finishRecognition(
    _ text: String,
    error: DictationError? = nil,
    detectedLocale: Locale? = nil
  ) {
    switch (captureResult, error) {
    case (.success(let reason), nil):
      self.detectedLocale = detectedLocale
      finish(.finished(text, reason: reason))
    case (.failure(let failure), _):
      finish(.failed(failure, partialText: text))
    default:
      finish(.failed(error ?? .recognitionFailed, partialText: text))
    }
  }
}

// MARK: - Microphone

@MainActor
protocol DictationCapture: AnyObject {
  func reserveInput(onInterruption: (@MainActor @Sendable () -> Void)?) throws
  func start(
    maximumDuration: TimeInterval,
    management: AudioSessionManagement,
    onSamples: @escaping @Sendable ([Float]) -> Void,
    onEvent: @escaping @MainActor (AudioEvent) -> Void
  ) async throws
  func pause()
  func discard()
}

extension MicrophoneCapture: DictationCapture {}
