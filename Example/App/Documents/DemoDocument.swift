import Combine
import Foundation
import VoiceComposer

/// Every window has separate chat and notes documents, each with its own draft.
@MainActor
final class DemoDocument: ObservableObject {
  enum Kind {
    case chat
    case notes
  }

  enum Controls: String, CaseIterable {
    case textFirst = "Text first"
    case audioFirst = "Audio first"
    case direct = "Direct actions"
    case textOnly = "Text only"
    case audioOnly = "Audio only"

    var mode: SubmissionMode {
      switch self {
      case .textFirst:
        .textAndAudio(.formatPicker(defaultFormat: .text))
      case .audioFirst:
        .textAndAudio(.formatPicker(defaultFormat: .audio))
      case .direct:
        .textAndAudio(.directActions)
      case .textOnly:
        .textOnly
      case .audioOnly:
        .audioOnly
      }
    }
  }

  enum Theme: String, CaseIterable {
    case intelligence = "Apple Intelligence"
    case aurora = "Aurora"
    case sunset = "Sunset"
    case accent = "App accent"

    var value: VoiceComposerTheme {
      switch self {
      case .intelligence:
        .intelligence
      case .aurora:
        .aurora
      case .sunset:
        .sunset
      case .accent:
        .accent
      }
    }
  }

  let kind: Kind
  @Published private(set) var session: VoiceComposerSession
  @Published private(set) var entries: [DemoEntry] = []
  @Published var draft = ""
  @Published var locale: Locale?
  @Published var controls = Controls.textFirst
  @Published var theme = Theme.intelligence
  @Published var native = false

  #if DEBUG
    @Published private(set) var usesSample: Bool
    @Published var rejectNext = false
  #endif

  init(_ kind: Kind) {
    self.kind = kind

    #if DEBUG
      let arguments = ProcessInfo.processInfo.arguments
      let sample = !arguments.contains("-live")
      usesSample = sample
      session = sample ? makeDemoSession() : VoiceComposerSession()
      native = arguments.contains("-native")
      rejectNext = arguments.contains("-fail-first")

      if let index = arguments.firstIndex(of: "-theme"), index + 1 < arguments.count {
        theme = Theme.allCases.first { "\($0)" == arguments[index + 1] } ?? theme
      }

      if arguments.contains("-direct") {
        controls = .direct
      } else if arguments.contains("-audio-first") {
        controls = .audioFirst
      } else if arguments.contains("-text-only") {
        controls = .textOnly
      } else if arguments.contains("-audio-only") {
        controls = .audioOnly
      }
    #else
      session = VoiceComposerSession()
    #endif
  }

  var configuration: VoiceComposerConfiguration {
    var configuration = VoiceComposerConfiguration()
    configuration.locale = locale ?? .current
    configuration.submissionMode = controls.mode
    configuration.theme = theme.value
    configuration.submitAction = kind == .notes ? .save : .send
    return configuration
  }

  func insertDate() {
    guard draft.isEmpty, !session.hasDraft else {
      return
    }

    draft = Date.now.formatted(date: .abbreviated, time: .omitted) + "\n"
  }

  func accept(_ output: VoiceComposerOutput) async throws {
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-slow-accept") {
        try await Task.sleep(for: .seconds(2))
      }

      if rejectNext {
        rejectNext = false
        throw DemoError.rejectedForTesting
      }
    #endif

    let content: DemoEntry.Content
    switch output {
    case .text(let text):
      content = .text(text)
    case .audio(let recording):
      let copy = try await DemoRecording.copy(recording)
      content = .audio(copy)
    }

    entries.append(DemoEntry(content: content))
  }
}

#if DEBUG
  // MARK: - Scripted Input

  extension DemoDocument {
    private enum DemoError: Error {
      case rejectedForTesting
    }

    func toggleInput() {
      guard session.phase == .idle, !session.hasDraft else {
        return
      }

      usesSample.toggle()
      session = usesSample ? makeDemoSession() : VoiceComposerSession()
    }
  }
#endif
