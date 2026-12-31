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
/// Enhancement runs only when the user asks for it, and they can undo it. If it fails, the panel
/// keeps the original text and reports ``VoiceComposerError/enhancementFailed``.
public enum TextEnhancement: Sendable {
  /// Uses ``VoiceComposerConfiguration/defaultProofreader`` when it's available for
  /// ``VoiceComposerConfiguration/locale``.
  ///
  /// By default, the panel uses the on-device Apple model on iOS 26, macOS 26 and later.
  /// It fixes punctuation and capital letters and removes hesitations and repetitions.
  /// A result that adds or reorders words or changes a digit counts as a failure.
  case automatic

  /// Hides the button.
  case disabled

  /// Calls your function with the current text and ``VoiceComposerConfiguration/locale``.
  ///
  /// The function runs off the main actor unless you isolate it. The panel shows its result
  /// without checking it for lost or added words. Throwing an error or returning blank text
  /// counts as a failure.
  ///
  /// The task is cancelled when the user cancels, edits the text or discards the draft, and when
  /// the panel leaves the screen. A result that arrives later is ignored.
  case custom(@Sendable (String, Locale) async throws -> String)
}

/// What the composer needs the audio session for.
public enum AudioOperation: Sendable, Equatable {
  /// Recording a new take.
  case record

  /// Playing back the draft.
  case play
}

/// Who sets up the shared audio session for recording and playback.
///
/// Only one composer in the app can record or play at a time, whichever option you choose.
public enum AudioSessionManagement: Sendable {
  /// The composer activates `AVAudioSession` for each operation and deactivates it afterward.
  ///
  /// It uses the `playAndRecord` category for recording and `playback` for playback. It notifies
  /// other apps on deactivation but doesn't restore your previous category. Native macOS has no
  /// shared audio session, so there is nothing to set up.
  case automatic

  /// Your app sets up the audio session.
  ///
  /// The composer calls the function on the main actor before each take and each start of
  /// playback, including after a seek during playback. Activate your session and return a new
  /// grant, or return `nil` to refuse. A refusal is reported as
  /// ``VoiceComposerError/audioAccessDenied``.
  ///
  /// ```swift
  /// configuration.audioSessionManagement = .manual { operation in
  ///   guard let token = await audioCoordinator.acquire(operation) else {
  ///     return nil
  ///   }
  ///
  ///   return AudioSessionGrant {
  ///     await audioCoordinator.release(token)
  ///   }
  /// }
  /// ```
  ///
  /// Requests can overlap when the user cancels one and starts another. Count the grants and
  /// deactivate the session only after the last one is released. To take the session back
  /// during an operation, call ``VoiceComposerSession/revokeAudioAccess()``.
  ///
  /// The function is also called on macOS. The system still asks for microphone access separately.
  case manual(@MainActor @Sendable (AudioOperation) async -> AudioSessionGrant?)
}

/// Permission to use your app's audio session for one operation.
///
/// Return a new grant for each request to ``AudioSessionManagement/manual(_:)``.
public struct AudioSessionGrant: Sendable {
  let release: @MainActor @Sendable () async -> Void

  /// Creates a grant with a function that releases it.
  ///
  /// The composer calls the function once, on the main actor, after it stops using audio. It also
  /// releases a grant that arrives after the operation was cancelled. A newer grant may be active
  /// by then, so release only what belongs to this one.
  ///
  /// The next operation waits until the function returns.
  ///
  /// - Parameter onRelease: Releases the resources behind this grant.
  public init(onRelease: @escaping @MainActor @Sendable () async -> Void) {
    self.release = onRelease
  }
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

  /// The language of dictation and enhancement. Defaults to the current locale.
  ///
  /// The panel doesn't detect the spoken language. If people may speak a language other than their
  /// device's, let them choose it. A change applies from the next take.
  ///
  /// The system limits how many speech languages an app can reserve. At the limit, a new language
  /// replaces another one, which may have to download again later.
  public var locale: Locale = .current

  /// The longest recording in seconds, across all takes and without pauses. Defaults to 300.
  ///
  /// At the limit, recording stops and the panel reports
  /// ``VoiceComposerError/recordingLimitReached``. The user can still send the draft.
  /// A change applies from the next take.
  public var maximumRecordingDuration: TimeInterval = 300

  /// Who sets up the shared audio session. Defaults to ``AudioSessionManagement/automatic``.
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
