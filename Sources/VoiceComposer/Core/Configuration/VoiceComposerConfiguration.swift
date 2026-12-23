import Foundation

/// Which representation to deliver after confirmation.
public enum MessageFormat: Sendable, Equatable {
  case text
  case audio
}

/// The outputs the receiving application accepts.
public enum SubmissionMode: Sendable, Equatable {
  case textOnly
  case audioOnly

  /// The user sends either one. The primary format gets the prominent button.
  case textAndAudio(primary: MessageFormat = .text)
}

/// What the buttons that confirm a result show. VoiceOver always reads the full action.
public enum SubmitButtonStyle: Sendable, Equatable {
  /// On the Mac, where both buttons share a row, the secondary one keeps its title.
  case iconOnly

  /// Adds a short title where it fits.
  case titleAndIcon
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

  /// Requests can overlap after cancellation. Count outstanding grants and deactivate
  /// the shared session only after the last one returns.
  /// Activate the app's audio session and return a grant, or return nil to deny the operation.
  /// Call `VoiceComposerSession/revokeAudioAccess()` to interrupt an active operation.
  case manual(@MainActor @Sendable (AudioOperation) async -> AudioSessionGrant?)
}

/// One use of the host's audio session. Create a new grant for each successful request.
public struct AudioSessionGrant: Sendable {
  let release: @MainActor @Sendable () async -> Void

  /// Called once when the composer no longer uses this grant, including a late grant
  /// after cancellation. A newer grant may already be active. Release only this request’s
  /// resources. A new operation waits for the previous active grant to finish releasing.
  public init(onRelease: @escaping @MainActor @Sendable () async -> Void) {
    self.release = onRelease
  }
}

/// Options for a composer. The default offers both formats, with text as the primary one.
public struct VoiceComposerConfiguration: Sendable {
  public var submissionMode: SubmissionMode = .textAndAudio(primary: .text)
  public var submitButtonStyle: SubmitButtonStyle = .iconOnly
  public var submitAction: SubmitAction = .send
  public var textEnhancement: TextEnhancement = .automatic
  /// The language of dictation. The panel doesn't detect it, and people often speak a language
  /// other than their device's. Let them choose when that can happen.
  ///
  /// The system limits how many speech locales an app may reserve.
  /// At that limit, a new language replaces another one, which may have to download again later.
  public var locale: Locale = .current

  /// Total recorded seconds, excluding pauses.
  public var maximumRecordingDuration: TimeInterval = 300

  /// On native macOS there is no shared AVAudioSession to configure.
  public var audioSessionManagement: AudioSessionManagement = .automatic

  /// The panel's light and main color. It can change while a draft is open.
  public var theme: VoiceComposerTheme = .accent

  public init() {}
}
