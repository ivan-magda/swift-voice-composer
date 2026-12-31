import Foundation

/// What the composer is doing now.
public enum VoiceComposerPhase: Equatable, Sendable {
  /// There is no draft.
  case idle

  /// A take is starting. The system may be asking for permission.
  case preparing

  /// The microphone is recording.
  case recording

  /// Recording has stopped, and the last sound is being saved.
  case finishing

  /// The recording is paused. The user can play it, add to it or send it.
  ///
  /// The last words may still be on their way.
  case reviewing

  /// The draft is open as text, typed or transcribed.
  case editing

  /// The text is being enhanced.
  case enhancing

  /// The audio file is being prepared, or your submission handler is running.
  ///
  /// The draft can't be changed or discarded until the handler finishes.
  case submitting
}

enum RecognitionState: Equatable {
  case disabled
  case preparing
  case listening
  case finalizing
  case ready
  case incomplete

  var isPending: Bool {
    self == .listening || self == .preparing || self == .finalizing
  }
}

enum PlaybackState: Equatable {
  case stopped
  case starting(UUID)
  case playing(UUID)
}

enum ComposerNotice: Equatable {
  case failure(VoiceComposerError)
  case rejected
}

struct VoiceDraft {
  var attempt = UUID()
  var duration: TimeInterval = 0
  var levels: [Float] = []
  var isReadable = false
  var isComplete = true
  var audioSettled = false
  var atLimit = false

  var prefix = ""
  var fragment = ""
  var missingWords = false
  var awaitingPresentation = false
  var recognition = RecognitionState.disabled
  /// In percent. `nil` when nothing has to download.
  /// Outlasts the recording when a short take ends before the download does.
  var modelDownload: Int?

  /// Readings of one packet arrive together. The light should answer the loudest of them.
  var loudness: Float {
    levels.suffix(3).max() ?? 0
  }

  var transcript: String {
    [prefix, fragment].filter { !$0.isEmpty }.joined(separator: " ")
  }

  mutating func finishPreparation() {
    if recognition == .preparing {
      recognition = .listening
    }
  }
}

struct Suggestion {
  let id: UUID
  let text: String
}

struct TextRevision {
  let text: String
  let selection: NSRange
}

struct EditorState {
  var text = ""
  var selection = NSRange(location: 0, length: 0)
  var isComposing = false
  var request: UUID?
  var unchangedRequest: UUID?
  var reveal: Suggestion?
  var beforeEnhancement: TextRevision?

  var visibleText: String {
    reveal?.text ?? text
  }

  mutating func finishReveal(id: UUID? = nil) {
    guard let reveal, id == nil || reveal.id == id else {
      return
    }

    beforeEnhancement = TextRevision(text: text, selection: selection)
    text = reveal.text
    selection = NSRange(location: text.utf16.count, length: 0)
    self.reveal = nil
  }
}

struct ComposerState {
  var configuration = VoiceComposerConfiguration()
  var draftMode: SubmissionMode?
  var stage = VoiceComposerPhase.idle
  var voice: VoiceDraft?
  /// The draft began as speech. It stays true after an edit retires the recording.
  var isSpoken = false
  var detectedLocale: Locale?

  var pendingStart: UUID?
  var delayedStart: UUID?
  var editor = EditorState()
  /// The person has yet to learn that an edit retires the recording.
  var explainsEditing = true
  var playback = PlaybackState.stopped
  var position: TimeInterval = 0
  var submission: UUID?
  var notice: ComposerNotice?
  var externalText: String?
  var syncedText = ""

  var phase: VoiceComposerPhase {
    if submission != nil {
      return .submitting
    }

    if editor.request != nil || editor.reveal != nil {
      return .enhancing
    }

    return stage
  }

  /// This take has kept the person waiting long enough to be worth explaining.
  var isDelayed: Bool {
    delayedStart != nil && delayedStart == pendingStart ?? voice?.attempt
  }

  var hasDraft: Bool {
    stage != .idle
  }

  var mode: SubmissionMode {
    draftMode ?? configuration.submissionMode
  }

  var allowsText: Bool {
    mode != .audioOnly && configuration.submissionMode != .audioOnly
  }

  var allowsAudio: Bool {
    mode != .textOnly && configuration.submissionMode != .textOnly
  }

  var canStart: Bool {
    phase == .idle && !editor.isComposing && (allowsText || allowsAudio)
  }

  /// Stays true while playback starts. Disabling its controls for that moment drops focus.
  var offersPlayback: Bool {
    phase == .reviewing && voice?.isReadable == true
  }

  var canResume: Bool {
    guard phase == .reviewing, let voice else {
      return false
    }

    guard allowsText || (allowsAudio && voice.isComplete && voice.isReadable) else {
      return false
    }

    let limit = RecordingLimit(seconds: configuration.maximumRecordingDuration)
    return voice.audioSettled && !voice.recognition.isPending && !voice.atLimit
      && voice.duration < limit.duration
  }

  var canEdit: Bool {
    guard allowsText, stage == .reviewing, submission == nil, let voice else {
      return false
    }

    return !voice.recognition.isPending && !voice.awaitingPresentation
  }

  var draftText: String {
    stage == .reviewing ? voice?.transcript ?? "" : editor.text
  }

  var canEnhance: Bool {
    if case .disabled = configuration.textEnhancement {
      return false
    }

    guard allowsText, !editor.isComposing else {
      return false
    }

    switch phase {
    case .reviewing:
      return canEdit && voice?.recognition == .ready
    case .editing:
      return !editor.text.isBlank
    default:
      return false
    }
  }

  var canUndoEnhancement: Bool {
    phase == .editing && allowsText && !editor.isComposing && editor.beforeEnhancement != nil
  }

  var canReturn: Bool {
    stage == .editing && voice != nil && submission == nil
  }

  func canSubmit(_ format: MessageFormat) -> Bool {
    if phase == .editing {
      return format == .text && allowsText && !editor.isComposing && !editor.text.isBlank
    }

    guard phase == .reviewing, let voice else {
      return false
    }

    switch format {
    case .audio:
      return allowsAudio && voice.isReadable && voice.isComplete
    case .text:
      return canEdit && voice.recognition == .ready && !voice.transcript.isBlank
    }
  }
}

extension String {
  var isBlank: Bool {
    allSatisfy(\.isWhitespace)
  }
}

// MARK: - Growing take

extension ComposerState {
  mutating func extendTake(attempt: UUID, to duration: TimeInterval, level: Float) {
    guard voice?.attempt == attempt, stage == .recording || stage == .finishing else {
      return
    }

    voice?.duration = duration
    voice?.levels.append(level)
  }
}

// MARK: - Dictation language

extension ComposerState {
  var enhancementConfiguration: VoiceComposerConfiguration {
    var options = configuration
    if isSpoken, let detectedLocale {
      options.locale = detectedLocale
    }

    return options
  }

  mutating func recordLanguage(_ locale: Locale?) {
    guard voice?.fragment.isBlank == false else {
      return
    }

    // A mixed or unidentified draft uses the app's proofreading language.
    if voice?.prefix.isEmpty == true {
      detectedLocale = locale
    } else if detectedLocale != locale {
      detectedLocale = nil
    }
  }
}
