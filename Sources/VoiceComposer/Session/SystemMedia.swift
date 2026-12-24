import Foundation

extension AudioExport: RecordingLease {}

extension VoiceComposerSession {
  /// Creates a session without a draft.
  ///
  /// This doesn't ask for microphone or speech recognition access. The system asks when the user
  /// starts the first take.
  public convenience init() {
    self.init(media: SystemMedia(), defaults: .standard)
  }
}

/// Connects one sequence of capture attempts to one process-local audio owner.
@MainActor
final class SystemMedia: ComposerMedia {
  var emit: ((ComposerEvent) -> Void)?

  private let audio = DraftAudio()
  private var starting: Task<Void, Never>?
  private var playing: Task<Void, Never>?
  private var speech: SpeechPipeline?
  private var results: Task<Void, Never>?
  private var timeout: Task<Void, Never>?

  isolated deinit {
    discard()
  }

  func start(id: UUID, configuration: VoiceComposerConfiguration) {
    cancelRecognition()

    do {
      try audio.reserveInput { [weak self] in
        self?.pause()
        self?.emit?(.action(.capture(.startFailed(attempt: id, error: .recordingInterrupted))))
      }
    } catch {
      let reason = error as? VoiceComposerError ?? .microphoneBusy
      emit?(.action(.capture(.startFailed(attempt: id, error: reason))))
      return
    }

    starting = Task { [weak self, audio] in
      do {
        let recognizer = try await Self.prepareSpeech(configuration) { [weak self] failure in
          self?.emit?(.action(.capture(.unavailable(attempt: id, error: failure))))
        }

        try Task.checkCancellation()
        guard self != nil else {
          recognizer?.cancel()
          return
        }

        try await audio.start(
          maximumDuration: configuration.maximumRecordingDuration,
          management: configuration.audioSessionManagement,
          onSamples: { recognizer?.append($0) },
          onEvent: { [weak self] event in
            self?.receive(event, id: id)
          }
        )

        guard !Task.isCancelled else {
          recognizer?.cancel()
          return
        }

        self?.started(id: id, recognizer: recognizer, mode: configuration.submissionMode)
      } catch {
        guard !Task.isCancelled else {
          return
        }

        audio.pause()
        let failure = error as? VoiceComposerError ?? .recordingFailed
        let reason = error is CancellationError ? nil : failure
        self?.emit?(.action(.capture(.startFailed(attempt: id, error: reason))))
      }
    }
  }

  func pause() {
    starting?.cancel()
    starting = nil
    audio.pause()
  }

  func discard() {
    starting?.cancel()
    starting = nil
    stopPlayback()
    cancelRecognition()
    audio.discard()
  }

  func revokeAccess() {
    audio.revokeAccess()
  }

  func interruptCapture() {
    audio.interruptCapture()
  }

  func export() async throws -> any RecordingLease {
    try await audio.export()
  }

  func play(id: UUID, from position: TimeInterval, management: AudioSessionManagement) {
    playing = Task { [weak self, audio] in
      do {
        try Task.checkCancellation()
        try await audio.play(
          from: position,
          management: management,
          onProgress: { [weak self] time in
            self?.emit?(.action(.player(.playbackProgress(id: id, position: time))))
          },
          onEnd: { [weak self] end in
            self?.emit?(.action(.player(.playbackEnded(id: id, end: end))))
          }
        )

        self?.emit?(.action(.player(.playbackStarted(id: id))))
      } catch {
        self?.emit?(.action(.player(.playbackEnded(id: id, end: PlaybackEnd(error)))))
      }
    }
  }

  func stopPlayback() {
    playing?.cancel()
    playing = nil
    audio.stopPlayback()
  }
}

// MARK: - Capture and transcription

extension SystemMedia {
  /// Voice can still be recorded without recognition, so only the text mode fails here.
  private static func prepareSpeech(
    _ configuration: VoiceComposerConfiguration,
    onUnavailable: (VoiceComposerError) -> Void
  ) async throws -> SpeechPipeline? {
    guard configuration.submissionMode != .audioOnly else {
      return nil
    }

    do {
      return try await AppleSpeech.prepare(locale: configuration.locale)
    } catch {
      try Task.checkCancellation()
      let denied = error as? SpeechFailure == .accessDenied
      let failure: VoiceComposerError = denied ? .recognitionAccessDenied : .recognitionUnavailable
      guard configuration.submissionMode != .textOnly else {
        throw failure
      }

      onUnavailable(failure)
      return nil
    }
  }

  private func started(
    id: UUID,
    recognizer: SpeechPipeline?,
    mode: SubmissionMode
  ) {
    starting = nil

    let fallback: RecognitionState = mode == .audioOnly ? .disabled : .incomplete
    let initial: RecognitionState = recognizer == nil ? fallback : .preparing

    speech = recognizer
    if let recognizer {
      listen(to: recognizer.events, id: id)
    }

    emit?(.action(.capture(.started(attempt: id, recognition: initial))))
  }

  private func receive(_ event: AudioEvent, id: UUID) {
    switch event {
    case .progress(let duration, let level):
      emit?(.action(.capture(.progress(attempt: id, duration: duration, level: level))))
    case .stopped(let duration, let complete, let error):
      // Close input only after the audio writer has delivered its final PCM batch.
      if let speech {
        speech.finish()
        scheduleTimeout(id: id)
      }

      emit?(.action(.capture(.stopped(attempt: id))))
      emit?(.audioReady(attempt: id, duration: duration, complete: complete, error: error))
    }
  }

  private func listen(to events: AsyncStream<SpeechEvent>, id: UUID) {
    results = Task { [weak self] in
      for await event in events {
        guard !Task.isCancelled else {
          break
        }

        switch event {
        case .ready:
          self?.emit?(.recognized(attempt: id, update: .ready))
        case .partial(let text):
          self?.emit?(.recognized(attempt: id, update: .partial(text)))
        case .final(let text):
          self?.cancelRecognition()
          self?.emit?(.recognized(attempt: id, update: .final(text)))
          return
        case .failed(let text):
          self?.cancelRecognition()
          self?.emit?(.recognized(attempt: id, update: .failed(text)))
          return
        }
      }
    }
  }

  private func scheduleTimeout(id: UUID) {
    timeout = Task { [weak self] in
      try? await Task.sleep(for: .seconds(8))
      guard !Task.isCancelled else {
        return
      }

      self?.cancelRecognition()
      self?.emit?(.recognized(attempt: id, update: .timedOut))
    }
  }

  private func cancelRecognition() {
    timeout?.cancel()
    results?.cancel()
    speech?.cancel()
    timeout = nil
    results = nil
    speech = nil
  }
}

// MARK: - Text improvement

extension SystemMedia {
  func supportsEnhancement(_ configuration: VoiceComposerConfiguration) -> Bool {
    switch configuration.textEnhancement {
    case .automatic:
      return AppleEnhancement.isAvailable(for: configuration.locale)
    case .custom:
      return true
    case .disabled:
      return false
    }
  }

  @concurrent
  func improve(_ text: String, configuration: VoiceComposerConfiguration) async throws -> String {
    switch configuration.textEnhancement {
    case .automatic:
      return try await AppleEnhancement.improve(text, locale: configuration.locale)
    case .custom(let improve):
      return try await improve(text, configuration.locale)
    case .disabled:
      throw VoiceComposerError.enhancementFailed
    }
  }
}
