import Foundation

/// Which representation to deliver after confirmation.
public enum MessageFormat: Sendable, Equatable {
  case text
  case audio
}

/// How the user picks a representation after pausing.
public enum SubmissionStyle: Sendable, Equatable {
  case formatPicker(defaultFormat: MessageFormat)
  case directActions
}

/// The outputs the receiving application accepts.
public enum SubmissionMode: Sendable, Equatable {
  case textOnly
  case audioOnly
  case textAndAudio(SubmissionStyle)

  var initialSelection: MessageFormat? {
    guard case .textAndAudio(.formatPicker(let format)) = self else {
      return nil
    }

    return format
  }
}

/// Describes what the app will do with the result.
public enum SubmitAction: Sendable, Equatable {
  case send
  case save
}

/// Enhancement is always user-initiated. A custom implementation gets only text and locale.
public enum TextEnhancement: Sendable {
  /// Offer the on-device Apple model where available.
  case automatic
  case disabled
  case custom(@Sendable (String, Locale) async throws -> String)
}

public enum AudioOperation: Sendable, Equatable {
  case record
  case play
}

/// Ownership of the shared iOS audio session.
public enum AudioSessionManagement: Sendable {
  case automatic

  /// Configure and activate the session before returning true.
  /// Call `VoiceComposerSession/revokeAudioAccess()` when access ends.
  case manual(@MainActor @Sendable (AudioOperation) async -> Bool)
}

/// Options for a composer. The default offers both formats with text selected.
public struct VoiceComposerConfiguration: Sendable {
  public var submissionMode: SubmissionMode = .textAndAudio(.formatPicker(defaultFormat: .text))
  public var submitAction: SubmitAction = .send
  public var textEnhancement: TextEnhancement = .automatic
  public var locale: Locale = .current

  /// Total recorded seconds, excluding pauses.
  public var maximumRecordingDuration: TimeInterval = 300

  /// On native macOS there is no shared AVAudioSession to configure.
  public var audioSessionManagement: AudioSessionManagement = .automatic

  public init() {}
}
