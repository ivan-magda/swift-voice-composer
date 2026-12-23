import Foundation

enum ComposerEvent {
  case configure(VoiceComposerConfiguration)
  case externalText(String)
  case action(ComposerAction)
  case recognized(UUID, RecognitionUpdate)
  case transcriptVisible(UUID)
  case audioReady(UUID, duration: TimeInterval, complete: Bool, error: VoiceComposerError?)
  case submitted(UUID, SubmissionResult)
}

enum ComposerAction {
  case capture(CaptureEvent)
  case player(PlayerEvent)
  case editor(EditorEvent)
  case select(MessageFormat)
  case submit(MessageFormat, SubmissionHandler)
  case discard
  case detach
}

enum CaptureEvent {
  case start
  case cancelStart
  case delayed(UUID)
  case unavailable(UUID, VoiceComposerError)
  case startFailed(UUID, VoiceComposerError?)
  case started(UUID, recognition: RecognitionState)
  case progress(UUID, duration: TimeInterval, level: Float)
  case pause
  case stopped(UUID)
}

enum PlayerEvent {
  case togglePlayback
  case seek(TimeInterval)
  case playbackStarted(UUID)
  case playbackProgress(UUID, TimeInterval)
  case playbackEnded(UUID, PlaybackEnd)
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
  case openEditor(Int)
  case edit(String, selection: NSRange, composing: Bool)
  case returnToRecording
  case enhance
  case enhanced(UUID, String?)
  case cancelEnhancement
  case revealed(UUID)
  case undoEnhancement
}

enum RecognitionUpdate {
  case ready
  case partial(String)
  case final(String)
  case failed(String)
  case timedOut
}

enum SubmissionResult {
  case accepted
  case rejected
  case exportFailed
}

enum ComposerEffect {
  case start(UUID)
  case cancelStart
  case pause
  case discardAudio
  case stopPlayback
  case play(UUID, TimeInterval)
  case enhance(UUID, String)
  case cancelEnhancement
  case submit(UUID, String?, SubmissionHandler)
  case notifyText(String)
  case report(VoiceComposerError)
}
