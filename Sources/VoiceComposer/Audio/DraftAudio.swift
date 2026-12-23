import Foundation

@MainActor
final class DraftAudio {
  private final class Capture {
    let access: AudioAccess
    let input = MicrophoneInput()
    var writer: Task<Void, Never>?

    init(access: AudioAccess) {
      self.access = access
    }
  }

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

  private(set) var lastCaptureTiming: CaptureTiming?
  private var reservation: AudioAccess?
  private var capture: Capture?
  private var playback: Playback?
  private var segments: [AudioSegment] = []
  private var complete = true

  private var frames: Int {
    segments.reduce(0) { $0 + $1.frames }
  }

  init(segments: [AudioSegment] = []) {
    self.segments = segments
    _ = Self.cleanup
  }

  isolated deinit {
    discard()
  }

  /// Reserve the device before asynchronous speech setup. No permission is requested yet.
  func reserveInput(
    onInterruption: (@MainActor @Sendable () -> Void)? = nil
  ) throws {
    guard reservation == nil, capture == nil else {
      throw VoiceComposerError.microphoneBusy
    }

    stopPlayback()
    reservation = try AudioAccess(for: .record, onInterruption: onInterruption)
  }

  func start(
    maximumDuration: TimeInterval,
    management: AudioSessionManagement,
    onSamples: @escaping @Sendable ([Float]) -> Void = { _ in },
    onEvent: @escaping @MainActor (AudioEvent) -> Void
  ) async throws {
    guard capture == nil else {
      throw VoiceComposerError.microphoneBusy
    }

    try Task.checkCancellation()
    let longest = Double(UInt32.max)
    let limit = min(maximumDuration * AudioSegment.sampleRate, longest).rounded(.down)
    guard let maximumFrames = Int(exactly: limit), maximumFrames > frames else {
      pause()
      throw VoiceComposerError.recordingLimitReached
    }

    stopPlayback()
    lastCaptureTiming = nil
    let take = try Capture(access: reservation ?? AudioAccess(for: .record))
    reservation = nil
    capture = take

    do {
      try await take.access.prepare(management: management) { [weak self] in
        self?.stopCapture(reason: .recordingInterrupted)
      }

      let rate = try await take.access.hardware.record(into: take.input)
      let first = try await take.input.firstChunk()
      try take.access.checkOwnership()

      let stream = AudioCapture(
        input: take.input,
        sampleRate: rate,
        previousFrames: frames,
        remainingFrames: maximumFrames - frames,
        workspace: segments.first?.file.workspace,
        onSamples: onSamples
      )
      write(take, stream: stream, first: first, onEvent: onEvent)
    } catch {
      guard capture === take else {
        throw take.access.stopError
      }

      pause()
      throw failure(error, fallback: .recordingFailed)
    }
  }

  func pause() {
    stopCapture(reason: nil)
  }

  func revokeAccess() {
    stopCapture(reason: .audioAccessDenied)
    finishPlayback(with: .failed(.audioAccessDenied), reason: .audioAccessDenied)
  }

  func interruptCapture() {
    let access = reservation ?? capture?.access
    access?.interrupt()
  }

  func discard() {
    capture?.writer?.cancel()
    pause()
    capture = nil
    stopPlayback()
    segments.removeAll()
    complete = true
  }

  func export() async throws -> AudioExport {
    guard complete, capture == nil else {
      throw VoiceComposerError.exportFailed
    }

    return try await AudioExport.encode(segments)
  }
}

// MARK: - Capture

extension DraftAudio {
  private func write(
    _ take: Capture,
    stream: AudioCapture,
    first: [Float],
    onEvent: @escaping @MainActor (AudioEvent) -> Void
  ) {
    // Defer callbacks until the caller has handled the successful return from start.
    take.writer = Task { [weak self] in
      let result = await stream.record(first: first) { event in
        if self?.capture === take {
          onEvent(event)
        }
      }

      guard self?.capture === take else {
        return
      }

      self?.stopCapture(reason: result.error)
      await take.access.shutdown?.value
      guard let self, capture === take else {
        return
      }

      lastCaptureTiming = take.input.live.timing
      capture = nil
      if let segment = result.segment {
        segments.append(segment)
      }

      complete = complete && result.complete
      onEvent(
        .stopped(
          duration: Double(frames) / AudioSegment.sampleRate,
          complete: complete,
          error: result.error
        )
      )
    }
  }

  private func stopCapture(reason: VoiceComposerError?) {
    reservation?.release(reason: reason)
    reservation = nil

    guard let capture else {
      return
    }

    capture.input.finish(throwing: reason)
    capture.access.release(reason: reason)

    if capture.writer == nil {
      self.capture = nil
    }
  }

  private func failure(_ error: Error, fallback: VoiceComposerError) -> Error {
    if error is CancellationError {
      return error
    }

    return error as? VoiceComposerError ?? fallback
  }
}

// MARK: - Playback

extension DraftAudio {
  func play(
    from position: TimeInterval,
    management: AudioSessionManagement,
    onProgress: @escaping @MainActor (TimeInterval) -> Void,
    onEnd: @escaping @MainActor (PlaybackEnd) -> Void
  ) async throws {
    guard capture == nil, reservation == nil, !segments.isEmpty else {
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
      throw failure(error, fallback: .playbackFailed)
    }
  }

  func stopPlayback() {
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
