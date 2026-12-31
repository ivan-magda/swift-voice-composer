import Foundation

/// Why playback stopped without the user asking for it.
package enum PlaybackEnd {
  case finished
  case interrupted
  case failed(VoiceComposerError)

  package init(_ error: any Error) {
    if error is CancellationError {
      self = .interrupted
    } else {
      self = .failed(error as? VoiceComposerError ?? .playbackFailed)
    }
  }
}

@MainActor
package final class DraftAudio {
  private let microphone = MicrophoneCapture()

  private final class Playback {
    let access: AudioAccess
    let onEnd: @MainActor (PlaybackEnd) -> Void
    var monitor: Task<Void, Never>?

    init(access: AudioAccess, onEnd: @escaping @MainActor (PlaybackEnd) -> Void) {
      self.access = access
      self.onEnd = onEnd
    }
  }

  private static let cleanup = Task { @concurrent in
    AudioWorkspace.removeOrphans()
  }

  var lastCaptureTiming: CaptureTiming? {
    microphone.lastCaptureTiming
  }

  private var playback: Playback?
  private var segments: [AudioSegment] = []
  private var complete = true

  private var frames: Int {
    segments.reduce(0) { $0 + $1.frames }
  }

  package convenience init() {
    self.init(segments: [])
  }

  init(segments: [AudioSegment]) {
    self.segments = segments
    _ = Self.cleanup
  }

  isolated deinit {
    discard()
  }

  package func reserveInput(
    onInterruption: (@MainActor @Sendable () -> Void)? = nil
  ) throws {
    stopPlayback()
    try microphone.reserveInput(onInterruption: onInterruption)
  }

  package func start(
    maximumDuration: TimeInterval,
    management: AudioSessionManagement,
    onSamples: @escaping @Sendable ([Float]) -> Void = { _ in },
    onEvent: @escaping @MainActor (AudioEvent) -> Void
  ) async throws {
    stopPlayback()
    let draft = CaptureDraft(
      frames: frames,
      workspace: segments.first?.file.workspace
    ) { [weak self] segment in
      self?.segments.append(segment)
    }

    try await microphone.start(
      maximumDuration: maximumDuration,
      management: management,
      addingTo: draft,
      onSamples: onSamples
    ) { [weak self] event in
      guard let self else {
        return
      }

      switch event {
      case .progress:
        onEvent(event)
      case .stopped(let duration, let takeComplete, let error):
        complete = complete && takeComplete
        onEvent(.stopped(duration: duration, complete: complete, error: error))
      }
    }
  }

  package func pause() {
    microphone.pause()
  }

  package func revokeAccess() {
    microphone.revokeAccess()
    finishPlayback(with: .failed(.audioAccessDenied), reason: .audioAccessDenied)
  }

  package func interruptCapture() {
    microphone.interruptCapture()
  }

  package func discard() {
    microphone.discard()
    stopPlayback()
    segments.removeAll()
    complete = true
  }

  package func export() async throws -> AudioExport {
    guard complete, !microphone.isCapturing else {
      throw VoiceComposerError.exportFailed
    }

    return try await AudioExport.encode(segments)
  }
}

// MARK: - Playback

extension DraftAudio {
  package func play(
    from position: TimeInterval,
    management: AudioSessionManagement,
    onProgress: @escaping @MainActor (TimeInterval) -> Void,
    onEnd: @escaping @MainActor (PlaybackEnd) -> Void
  ) async throws {
    guard !microphone.isBusy, !segments.isEmpty else {
      throw VoiceComposerError.playbackFailed
    }

    stopPlayback()
    let duration = Double(frames) / AudioSegment.sampleRate
    let start = (0..<duration).contains(position) ? position : 0
    let attempt = try Playback(access: AudioAccess(for: .play), onEnd: onEnd)
    playback = attempt

    do {
      try await attempt.access.prepare(management: management) { [weak self] in
        self?.finishPlayback(with: .interrupted)
      }

      let (end, signal) = AsyncStream<Void>.makeStream()
      try await attempt.access.hardware.play(segments, from: start) {
        signal.finish()
      }

      try attempt.access.checkOwnership()

      attempt.monitor = monitor(attempt, until: end) { elapsed in
        onProgress(min(start + elapsed, duration))
      }
    } catch {
      guard playback === attempt else {
        throw attempt.access.stopError
      }

      stopPlayback()
      if error is CancellationError {
        throw error
      }

      throw error as? VoiceComposerError ?? .playbackFailed
    }
  }

  package func stopPlayback() {
    finishPlayback(with: nil)
  }

  /// Reports the elapsed time until the last segment has been played.
  private func monitor(
    _ attempt: Playback,
    until end: AsyncStream<Void>,
    onElapsed: @escaping @MainActor (TimeInterval) -> Void
  ) -> Task<Void, Never> {
    Task { [weak self] in
      let ticker = Task {
        while !Task.isCancelled {
          try await Task.sleep(for: .milliseconds(40))

          if let elapsed = await attempt.access.hardware.elapsed(),
            self?.playback === attempt, !Task.isCancelled
          {
            onElapsed(elapsed)
          }
        }
      }
      defer { ticker.cancel() }

      _ = await end.first { @Sendable _ in true }
      if self?.playback === attempt {
        self?.finishPlayback(with: .finished)
      }
    }
  }

  private func finishPlayback(with end: PlaybackEnd?, reason: VoiceComposerError? = nil) {
    guard let playback else {
      return
    }

    playback.monitor?.cancel()
    playback.access.release(reason: reason)
    self.playback = nil

    if let end, playback.monitor != nil {
      playback.onEnd(end)
    }
  }
}
