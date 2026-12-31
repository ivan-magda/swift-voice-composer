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

typealias SubmissionHandler = @MainActor (VoiceComposerOutput) async throws -> Void
