import Foundation

/// The single representation confirmed by the user.
public enum VoiceComposerOutput: Sendable, Equatable {
  case text(String)
  case audio(VoiceRecording)
}

/// A temporary AAC recording in an M4A container.
public struct VoiceRecording: Sendable, Equatable {
  /// Copy the file before returning from the submission handler.
  public let fileURL: URL

  /// Recorded seconds across all segments, excluding pauses.
  public let duration: TimeInterval
}

/// A composer failure. Errors thrown by the receiver stay with the receiving app.
#if hasAttribute(nonexhaustive)
  @nonexhaustive
#endif
public enum VoiceComposerError: Error, Equatable, Sendable {
  case microphoneAccessDenied
  case microphoneBusy
  case audioInputUnavailable
  case audioAccessDenied

  case recordingFailed
  case recordingInterrupted
  case recordingLimitReached
  case insufficientStorage
  case playbackFailed
  case exportFailed

  case recognitionAccessDenied
  case recognitionUnavailable
  case recognitionFailed
  case recognitionTimedOut
  case enhancementFailed
}

typealias SubmissionHandler = @MainActor (VoiceComposerOutput) async throws -> Void
