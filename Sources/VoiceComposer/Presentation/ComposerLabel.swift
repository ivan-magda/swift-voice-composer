import Foundation

enum ComposerLabel: String {
  case placeholder
  case notePlaceholder
  case voicePlaceholder
  case start
  case pause
  case resume
  case delete
  case cancel
  case play
  case stop
  case seek
  case text
  case audio
  case sendText
  case sendAudio
  case saveText
  case saveAudio
  case restore
  case undoEnhancement
  case edit
  case check
  case warning
  case enhance
  case noChanges
  case enhancing
  case cancelEnhancement
  case preparing
  case listening
  case recording
  case partial
  case downloading
  case downloadingProgress
  case loading
  case finishing
  case preparingAudio
  case paused
  case sending
  case saving
  case rejected
  case restricted
  case noSpeech
  case incomplete
  case incompleteAudio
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

  var title: String {
    Bundle.module.localizedString(forKey: rawValue, value: nil, table: nil)
  }
}

extension VoiceComposerError {
  var label: ComposerLabel {
    switch self {
    case .microphoneAccessDenied: .microphoneAccessDenied
    case .microphoneBusy: .microphoneBusy
    case .audioInputUnavailable: .audioInputUnavailable
    case .audioAccessDenied: .audioAccessDenied
    case .recordingFailed: .recordingFailed
    case .recordingInterrupted: .recordingInterrupted
    case .recordingLimitReached: .recordingLimitReached
    case .insufficientStorage: .insufficientStorage
    case .playbackFailed: .playbackFailed
    case .exportFailed: .exportFailed
    case .recognitionAccessDenied: .recognitionAccessDenied
    case .recognitionUnavailable: .recognitionUnavailable
    case .recognitionFailed: .recognitionFailed
    case .recognitionTimedOut: .recognitionTimedOut
    case .enhancementFailed: .enhancementFailed
    }
  }
}
