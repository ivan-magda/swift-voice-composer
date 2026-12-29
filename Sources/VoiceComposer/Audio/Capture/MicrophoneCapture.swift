import Foundation

/// Owns the microphone through one attempt, independent of playback and saved drafts.
@MainActor
final class MicrophoneCapture {
  private final class Capture {
    let access: AudioAccess
    let input = MicrophoneInput()
    var writer: Task<Void, Never>?

    init(access: AudioAccess) {
      self.access = access
    }
  }

  private(set) var lastCaptureTiming: CaptureTiming?
  private var reservation: AudioAccess?
  private var capture: Capture?

  var isCapturing: Bool {
    capture != nil
  }

  var isBusy: Bool {
    reservation != nil || isCapturing
  }

  isolated deinit {
    discard()
  }

  /// Reserve the device before asynchronous speech setup. No permission is requested yet.
  func reserveInput(
    onInterruption: (@MainActor @Sendable () -> Void)? = nil
  ) throws {
    guard !isBusy else {
      throw VoiceComposerError.microphoneBusy
    }

    reservation = try AudioAccess(for: .record, onInterruption: onInterruption)
  }

  func start(
    maximumDuration: TimeInterval,
    management: AudioSessionManagement,
    onSamples: @escaping @Sendable ([Float]) -> Void = { _ in },
    onEvent: @escaping @MainActor (AudioEvent) -> Void
  ) async throws {
    try await start(
      maximumDuration: maximumDuration,
      management: management,
      addingTo: nil,
      onSamples: onSamples,
      onEvent: onEvent
    )
  }

  func start(
    maximumDuration: TimeInterval,
    management: AudioSessionManagement,
    addingTo draft: CaptureDraft?,
    onSamples: @escaping @Sendable ([Float]) -> Void,
    onEvent: @escaping @MainActor (AudioEvent) -> Void
  ) async throws {
    guard !isCapturing else {
      throw VoiceComposerError.microphoneBusy
    }

    try Task.checkCancellation()
    let frames = draft?.frames ?? 0
    let longest = Double(UInt32.max)
    let limit = min(maximumDuration * PCMWriter.sampleRate, longest).rounded(.down)
    guard let maximumFrames = Int(exactly: limit), maximumFrames > frames else {
      pause()
      throw VoiceComposerError.recordingLimitReached
    }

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
        remainingFrames: maximumFrames - frames,
        draft: draft,
        onSamples: onSamples
      )
      write(take, stream: stream, first: first, onEvent: onEvent)
    } catch {
      guard capture === take else {
        throw take.access.stopError
      }

      pause()
      if error is CancellationError {
        throw error
      }

      throw error as? VoiceComposerError ?? .recordingFailed
    }
  }

  func pause() {
    stopCapture(reason: nil)
  }

  func revokeAccess() {
    stopCapture(reason: .audioAccessDenied)
  }

  func interruptCapture() {
    let access = reservation ?? capture?.access
    access?.interrupt()
  }

  func discard() {
    capture?.writer?.cancel()
    pause()
    capture = nil
  }
}

// MARK: - Capture

extension MicrophoneCapture {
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
        stream.draft?.append(segment)
      }

      let frames = (stream.draft?.frames ?? 0) + result.frames
      onEvent(
        .stopped(
          duration: Double(frames) / PCMWriter.sampleRate,
          complete: result.complete,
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
}
