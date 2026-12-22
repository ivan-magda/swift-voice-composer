import Foundation

/// Holds the temporary file while the receiving app copies it.
protocol RecordingLease {
  var recording: VoiceRecording { get }
}

@MainActor
protocol ComposerMedia: AnyObject {
  var emit: ((ComposerEvent) -> Void)? { get set }

  func start(_ id: UUID, configuration: VoiceComposerConfiguration)
  func pause()
  /// Cancel any pending start, stop all media operations and release the draft.
  func discard()
  func revokeAccess()
  /// Stop a capture that the user did not stop, and report why.
  func interruptCapture()

  func play(_ id: UUID, from position: TimeInterval, management: AudioSessionManagement)
  func stopPlayback()
  func export() async throws -> any RecordingLease

  func supportsEnhancement(_ configuration: VoiceComposerConfiguration) -> Bool
  func improve(_ text: String, configuration: VoiceComposerConfiguration) async throws -> String
}

@MainActor
protocol ComposerObserver: AnyObject {
  func relinquishPanel()
  func render()
  func textDidChange(_ text: String)
  func report(_ error: VoiceComposerError)
}
