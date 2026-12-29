/// A problem setting up a speech model or dictating. On failure the session keeps the
/// words received so far. Use `@unknown default` when switching over this type.
#if hasAttribute(nonexhaustive)
  @nonexhaustive
#endif
public enum DictationError: Error, Equatable, Sendable {
  /// No local recognizer supports this language and writing system.
  case unsupportedLocale
  /// The selected model is missing. Check availability again.
  case modelNotInstalled
  /// The system couldn't finish the requested installation.
  case installationFailed
  /// The app has no free language reservations. Installation won't evict another language.
  case reservationLimitReached

  /// Microphone permission was denied or its usage description is missing.
  case microphoneAccessDenied
  /// The system denied speech recognition permission.
  case recognitionAccessDenied
  /// A different session owns audio in this process.
  case microphoneBusy
  /// The app or the system denied access to the audio session.
  case audioAccessDenied
  /// The microphone isn't delivering audio.
  case audioInputUnavailable
  /// An interruption prevented capture from starting or completing.
  case recordingInterrupted
  /// Capture failed or lost audio.
  case recordingFailed

  /// The selected recognizer is unavailable on this device.
  case recognitionUnavailable
  /// The recognizer failed to transcribe the entire take.
  case recognitionFailed
  /// The recognizer stopped responding after the end of input.
  case recognitionTimedOut
}

extension DictationError {
  init(captureError error: any Error) {
    switch error as? VoiceComposerError {
    case .microphoneAccessDenied:
      self = .microphoneAccessDenied
    case .microphoneBusy:
      self = .microphoneBusy
    case .audioAccessDenied:
      self = .audioAccessDenied
    case .audioInputUnavailable:
      self = .audioInputUnavailable
    case .recordingInterrupted:
      self = .recordingInterrupted
    default:
      self = .recordingFailed
    }
  }

  init(speechError error: any Error) {
    if let failure = error as? DictationError {
      self = failure
      return
    }

    switch error as? SpeechFailure {
    case .unavailable:
      self = .recognitionUnavailable
    case .accessDenied:
      self = .recognitionAccessDenied
    default:
      self = .recognitionFailed
    }
  }
}
