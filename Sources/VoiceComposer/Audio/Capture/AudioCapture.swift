import Foundation

enum AudioEvent: Sendable {
  case progress(duration: TimeInterval, level: Float)
  case stopped(duration: TimeInterval, complete: Bool, error: VoiceComposerError?)
}

struct CaptureResult: Sendable {
  let segment: AudioSegment?
  let error: VoiceComposerError?

  var complete: Bool {
    switch error {
    case nil, .recordingLimitReached, .recordingInterrupted, .audioAccessDenied:
      return segment != nil
    default:
      return false
    }
  }
}

/// The tap and the writer are independent of speech startup. Closing the channel drains the
/// accepted buffers before closing this segment and signaling the recognizer's end of input.
struct AudioCapture: Sendable {
  let input: MicrophoneInput
  let sampleRate: Double
  let previousFrames: Int
  let remainingFrames: Int
  let workspace: AudioWorkspace?
  let onSamples: @Sendable ([Float]) -> Void

  @concurrent
  func record(
    first: [Float],
    onEvent: @MainActor @Sendable (AudioEvent) -> Void
  ) async -> CaptureResult {
    // A busy main actor can miss old meter updates, but must never delay a disk write.
    // One packet yields several readings at once, so a single slot would lose most of them.
    let (levels, meter) = AsyncStream.makeStream(
      of: AudioEvent.self,
      bufferingPolicy: .bufferingNewest(16)
    )
    async let delivery: Void = deliver(levels, to: onEvent)
    let result = await write(first, meter: meter)
    meter.finish()
    await delivery
    return result
  }
}

// MARK: - Recording

extension AudioCapture {
  private func deliver(
    _ events: AsyncStream<AudioEvent>,
    to onEvent: @MainActor @Sendable (AudioEvent) -> Void
  ) async {
    for await event in events {
      await onEvent(event)
    }
  }

  private func write(
    _ first: [Float],
    meter: AsyncStream<AudioEvent>.Continuation
  ) async -> CaptureResult {
    do {
      let writer = try SegmentWriter(
        workspace: workspace ?? AudioWorkspace(),
        sampleRate: sampleRate,
        maximumFrames: remainingFrames
      )

      var failure = await drain(first: first, into: writer, meter: meter)
      if writer.reachedLimit {
        failure = .recordingLimitReached
      }

      let segment = try writer.close()
      let saved = segment?.frames ?? 0
      if saved < writer.frames {
        // The file services can also accept frames silently and never store them.
        failure = .insufficientStorage
      } else if saved == 0 && failure == nil {
        failure = .recordingFailed
      }

      return CaptureResult(segment: segment, error: failure)
    } catch {
      return CaptureResult(segment: nil, error: audioFileError(error, fallback: .recordingFailed))
    }
  }
}

// MARK: - Buffer delivery

extension AudioCapture {
  private func drain(
    first: [Float],
    into writer: SegmentWriter,
    meter: AsyncStream<AudioEvent>.Continuation
  ) async -> VoiceComposerError? {
    do {
      try Task.checkCancellation()
      let samples = try writer.append(first)
      publish(samples, frames: writer.frames, meter: meter)
      guard !writer.reachedLimit else {
        return .recordingLimitReached
      }

      var failure: VoiceComposerError?
      do {
        for try await chunk in input.chunks {
          let samples = try writer.append(chunk)
          publish(samples, frames: writer.frames, meter: meter)
          if writer.reachedLimit {
            return .recordingLimitReached
          }
        }
      } catch {
        failure = audioFileError(error, fallback: .recordingFailed)
      }

      let final = try writer.flush()
      publish(final, frames: writer.frames, meter: meter)
      return failure
    } catch {
      return audioFileError(error, fallback: .recordingFailed)
    }
  }

  private func publish(
    _ samples: [Float],
    frames: Int,
    meter: AsyncStream<AudioEvent>.Continuation
  ) {
    guard !samples.isEmpty else {
      return
    }

    onSamples(samples)

    // A live packet lasts about 100 ms, longer than a syllable's attack.
    // Resampling makes the first one a few frames shorter.
    let windows = max(1, Int((Double(samples.count) * 30 / AudioSegment.sampleRate).rounded()))
    let start = previousFrames + frames - samples.count
    for window in 0..<windows {
      let lower = window * samples.count / windows
      let upper = (window + 1) * samples.count / windows
      let duration = Double(start + upper) / AudioSegment.sampleRate
      meter.yield(.progress(duration: duration, level: level(of: samples[lower..<upper])))
    }
  }

  private func level(of samples: ArraySlice<Float>) -> Float {
    let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(max(1, samples.count))
    let decibels = 10 * log10(max(power, 0.000_001))
    return min(max((decibels + 60) / 60, 0), 1)
  }
}
