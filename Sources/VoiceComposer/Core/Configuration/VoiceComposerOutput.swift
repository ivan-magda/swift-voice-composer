import Foundation

/// The result the user chose to send, in one format.
public enum VoiceComposerOutput: Sendable, Equatable {
  /// The typed text or the transcript. It is never blank.
  case text(String)

  /// The recording as a temporary file. Copy it before your handler returns.
  case audio(VoiceRecording)
}

/// A temporary audio file with all takes of a draft.
///
/// The file is mono AAC in an M4A container.
public struct VoiceRecording: Sendable, Equatable {
  /// The location of the temporary file.
  ///
  /// The composer deletes the file after your submission handler returns or throws, so copy it
  /// inside the handler. Another attempt creates a new file.
  public let fileURL: URL

  /// The length of the recording in seconds, across all takes and without pauses.
  public let duration: TimeInterval
}

/// A problem inside the composer.
///
/// The panel shows a message for each error, so you don't have to. Errors that your submission
/// handler throws are never reported here.
///
/// New cases may appear in later versions. Add `@unknown default` when you switch over this type.
#if hasAttribute(nonexhaustive)
  @nonexhaustive
#endif
public enum VoiceComposerError: Error, Equatable, Sendable {
  /// The user or a restriction denies microphone access, or the app's Info.plist has no
  /// `NSMicrophoneUsageDescription`.
  case microphoneAccessDenied

  /// Another composer in the app is recording or playing.
  case microphoneBusy

  /// No microphone is connected, or it delivers no sound.
  case audioInputUnavailable

  /// The composer can't use audio.
  ///
  /// The causes are a refused ``AudioSessionManagement/manual(_:)`` request, a call to
  /// ``VoiceComposerSession/revokeAudioAccess()``, an audio session that can't be activated,
  /// or playback while another composer in the app uses audio.
  case audioAccessDenied

  /// Recording couldn't start or stopped because of a failure.
  ///
  /// If some sound was saved, the user can play it but not send it as audio.
  case recordingFailed

  /// The system stopped the recording, for example for a phone call, a change of microphone or
  /// a move to the background.
  ///
  /// The sound recorded so far stays in the draft. Recording doesn't resume on its own.
  case recordingInterrupted

  /// The recording reached ``VoiceComposerConfiguration/maximumRecordingDuration``.
  ///
  /// The draft is complete and can be sent.
  case recordingLimitReached

  /// The device ran out of storage during recording.
  ///
  /// If some sound was saved, the user can play it but not send it as audio.
  case insufficientStorage

  /// The recording couldn't be played. It stays in the draft.
  case playbackFailed

  /// The audio file couldn't be prepared, so your submission handler wasn't called.
  ///
  /// The draft stays, and the user can try again.
  case exportFailed

  /// The user or a restriction denies speech recognition.
  ///
  /// Recording continues without a transcript, except in ``SubmissionMode/textOnly``, where it
  /// doesn't start.
  case recognitionAccessDenied

  /// The device can't transcribe ``VoiceComposerConfiguration/locale``.
  ///
  /// On systems that use `SFSpeechRecognizer`, this also means that the app's Info.plist has no
  /// `NSSpeechRecognitionUsageDescription`. Recording continues without a transcript, except in
  /// ``SubmissionMode/textOnly``, where it doesn't start.
  case recognitionUnavailable

  /// Transcription stopped because of a failure.
  ///
  /// The words recognized so far stay. The user has to open the text and check it before
  /// sending it.
  case recognitionFailed

  /// Transcription didn't finish in time after recording stopped.
  ///
  /// The words recognized so far stay. The user has to open the text and check it before
  /// sending it.
  case recognitionTimedOut

  /// The text couldn't be enhanced. The panel keeps the original.
  case enhancementFailed
}

typealias SubmissionHandler = @MainActor (VoiceComposerOutput) async throws -> Void
