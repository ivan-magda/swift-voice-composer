import Foundation

enum ComposerEvent {
  case configure(VoiceComposerConfiguration)
  case externalText(String)
  case action(ComposerAction)
  case recognized(attempt: UUID, update: RecognitionUpdate)
  case transcriptVisible(attempt: UUID)
  case audioReady(
    attempt: UUID,
    duration: TimeInterval,
    complete: Bool,
    error: VoiceComposerError?
  )
  case submitted(id: UUID, result: SubmissionResult)
}

enum ComposerAction {
  case capture(CaptureEvent)
  case player(PlayerEvent)
  case editor(EditorEvent)
  case submit(MessageFormat, handler: SubmissionHandler)
  case discard
  case detach
}

enum CaptureEvent {
  case start
  case cancelStart
  case delayed(attempt: UUID)
  case unavailable(attempt: UUID, error: VoiceComposerError)
  case startFailed(attempt: UUID, error: VoiceComposerError?)
  case started(attempt: UUID, recognition: RecognitionState)
  case progress(attempt: UUID, duration: TimeInterval, level: Float)
  case pause
  case stopped(attempt: UUID)
}

enum PlayerEvent {
  case togglePlayback
  case seek(position: TimeInterval)
  case playbackStarted(id: UUID)
  case playbackProgress(id: UUID, position: TimeInterval)
  case playbackEnded(id: UUID, end: PlaybackEnd)
}

/// Why playback stopped without the user asking for it.
enum PlaybackEnd {
  case finished
  case interrupted
  case failed(VoiceComposerError)

  init(_ error: any Error) {
    if error is CancellationError {
      self = .interrupted
    } else {
      self = .failed(error as? VoiceComposerError ?? .playbackFailed)
    }
  }
}

enum EditorEvent {
  case openEditor(offset: Int)
  case edit(String, selection: NSRange, composing: Bool)
  case returnToRecording
  case enhance
  case enhanced(id: UUID, text: String?)
  case cancelEnhancement
  case revealed(id: UUID)
  case undoEnhancement
}

enum RecognitionUpdate {
  case downloadingModel(percent: Int)
  case ready
  case partial(String)
  case final(String)
  case failed(String, DictationError)
  case timedOut
}

enum SubmissionResult {
  case accepted
  case rejected
  case exportFailed
}

enum ComposerEffect {
  case start(id: UUID)
  case cancelStart
  case pause
  case discardAudio
  case stopPlayback
  case play(id: UUID, position: TimeInterval)
  case enhance(id: UUID, text: String)
  case cancelEnhancement
  case submit(id: UUID, text: String?, handler: SubmissionHandler)
  case notifyText(String)
  case report(VoiceComposerError)
}
