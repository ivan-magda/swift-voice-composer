import Foundation
import VoiceComposerProofreading

/// The form in which the user sends a draft.
public enum MessageFormat: Sendable, Equatable {
  /// The typed text or the transcript.
  case text

  /// The recording as an audio file.
  case audio
}

/// The formats your app accepts.
///
/// A draft keeps the mode it started with. If you change the mode while a draft is open, formats
/// you remove become unavailable at once, and formats you add apply to the next draft.
public enum SubmissionMode: Sendable, Equatable {
  /// The user types or dictates and sends text. They can play the recording but not send it.
  case textOnly

  /// The user records and sends audio.
  ///
  /// The panel has no text field, transcription or enhancement, and doesn't ask for
  /// speech recognition access.
  case audioOnly

  /// The user sends either format. The primary one gets the prominent button.
  ///
  /// Editing the transcript removes the recording, so only text can be sent after that.
  case textAndAudio(primary: MessageFormat = .text)
}

/// What the submit buttons show.
///
/// VoiceOver reads the full action in either style.
public enum SubmitButtonStyle: Sendable, Equatable {
  /// Shows only a symbol.
  ///
  /// On the Mac, the secondary button still has a title, because both buttons share a row.
  case iconOnly

  /// Adds a short title, such as "Text" or "Audio".
  ///
  /// On iOS, the titles disappear when the panel is too narrow or the text size is one of the
  /// accessibility sizes.
  case titleAndIcon
}

/// What your app does with the result, as described to the user.
///
/// This changes only labels and symbols. Your submission handler does the work.
public enum SubmitAction: Sendable, Equatable {
  /// Shows an arrow and message wording, such as "Send text".
  case send

  /// Shows a checkmark and note wording, such as "Save text".
  case save
}

/// How the Enhance button improves the text.
///
/// The built-in engine checks the current text and requires support for every language
/// it identifies. Custom engines receive the reported locale when the takes that added
/// words agree. Otherwise they receive ``VoiceComposerConfiguration/locale``.
///
/// Enhancement runs only when the user asks for it, and they can undo it. If it fails, the panel
/// keeps the original text and reports `VoiceComposerError.enhancementFailed`.
public enum TextEnhancement: Sendable {
  /// Uses ``VoiceComposerConfiguration/defaultProofreader`` when it supports the draft's language.
  ///
  /// By default, the panel uses the on-device Apple model on iOS 26, macOS 26 and later.
  /// It fixes punctuation and capital letters and removes hesitations and repetitions.
  /// A result that adds or reorders words or changes a digit counts as a failure.
  case automatic

  /// Hides the button.
  case disabled

  /// Calls your function with the current text and the proofreading locale.
  ///
  /// The function runs off the main actor unless you isolate it. The panel shows its result
  /// without checking it for lost or added words. Throwing an error or returning blank text
  /// counts as a failure.
  ///
  /// The task is cancelled when the user cancels, edits the text or discards the draft, and when
  /// the panel leaves the screen. A result that arrives later is ignored.
  case custom(@Sendable (String, Locale) async throws -> String)
}

/// The options of a composer.
///
/// By default, the user can send text or audio, with text as the primary format.
///
/// ```swift
/// var configuration = VoiceComposerConfiguration()
/// configuration.submitAction = .save
/// configuration.theme = .intelligence
/// ```
public struct VoiceComposerConfiguration: Sendable {
  /// The formats your app accepts.
  ///
  /// Defaults to ``SubmissionMode/textAndAudio(primary:)`` with text as the primary format.
  public var submissionMode: SubmissionMode = .textAndAudio(primary: .text)

  /// What the submit buttons show. Defaults to ``SubmitButtonStyle/iconOnly``.
  public var submitButtonStyle: SubmitButtonStyle = .iconOnly

  /// Whether the panel speaks of sending or saving. Defaults to ``SubmitAction/send``.
  public var submitAction: SubmitAction = .send

  /// How the Enhance button improves the text. Defaults to ``TextEnhancement/automatic``.
  public var textEnhancement: TextEnhancement = .automatic

  /// The proofreader for ``TextEnhancement/automatic``. Defaults to the on-device Apple model.
  ///
  /// Assign the same `Proofreader` you use in your own editor to share its availability check
  /// and corrections with the panel. ``TextEnhancement/custom(_:)`` overrides this choice.
  /// Each request uses the proofreader and locale selected when the user taps Enhance.
  public var defaultProofreader: Proofreader = .onDevice

  /// The on-device recognizer for the next take. Defaults to Apple Speech.
  ///
  /// A custom recognizer may install its assets while recording. Audio-only drafts skip setup.
  public var speechRecognition: SpeechRecognition = .apple

  /// The requested dictation language. Defaults to the current locale.
  ///
  /// Apple Speech uses this language from the next take. The built-in proofreader uses
  /// its region when the text matches the language and script. Custom proofreaders use
  /// it as a fallback when dictation supplies no common language.
  ///
  /// The system limits how many speech languages an app can reserve. At the limit, a new language
  /// replaces another one, which may have to download again later.
  public var locale: Locale = .current

  /// The longest recording in seconds, across all takes and without pauses. Defaults to 300.
  ///
  /// At the limit, recording stops and the panel reports
  /// `VoiceComposerError.recordingLimitReached`. The user can still send the draft.
  /// A change applies from the next take.
  public var maximumRecordingDuration: TimeInterval = 300

  /// Who sets up the shared audio session. Defaults to `AudioSessionManagement.automatic`.
  ///
  /// A change applies from the next recording or playback.
  public var audioSessionManagement: AudioSessionManagement = .automatic

  /// The colors of the panel. Defaults to ``VoiceComposerTheme/accent``.
  ///
  /// You can change the theme while a draft is open.
  public var theme: VoiceComposerTheme = .accent

  /// Creates a configuration with the default options.
  public init() {}
}

// MARK: - Proofreading

extension VoiceComposerConfiguration {
  var proofreader: Proofreader? {
    switch textEnhancement {
    case .automatic:
      defaultProofreader
    case .disabled:
      nil
    case .custom(let improve):
      .custom(proofread: improve)
    }
  }
}
