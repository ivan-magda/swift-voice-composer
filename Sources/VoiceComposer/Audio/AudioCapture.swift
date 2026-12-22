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
    // A busy main actor can miss a meter update, but must never delay a disk write.
    let (levels, meter) = AsyncStream.makeStream(
      of: AudioEvent.self,
      bufferingPolicy: .bufferingNewest(1)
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

      var pace = MeterPace()
      var failure = await drain(first: first, into: writer, pace: &pace, meter: meter)
      if let level = pace.remainder(at: writer.frames) {
        meter.yield(.progress(duration: time(at: writer.frames), level: level))
      }

      if writer.reachedLimit {
        failure = .recordingLimitReached
      }

      let segment = try writer.close()
      if segment == nil, failure == nil {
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
    pace: inout MeterPace,
    meter: AsyncStream<AudioEvent>.Continuation
  ) async -> VoiceComposerError? {
    do {
      try Task.checkCancellation()
      let samples = try writer.append(first)
      publish(samples, frames: writer.frames, pace: &pace, meter: meter)
      guard !writer.reachedLimit else {
        return .recordingLimitReached
      }

      var failure: VoiceComposerError?
      do {
        for try await chunk in input.chunks {
          let samples = try writer.append(chunk)
          publish(samples, frames: writer.frames, pace: &pace, meter: meter)
          if writer.reachedLimit {
            return .recordingLimitReached
          }
        }
      } catch {
        failure = audioFileError(error, fallback: .recordingFailed)
      }

      let final = try writer.flush()
      publish(final, frames: writer.frames, pace: &pace, meter: meter)
      return failure
    } catch {
      return audioFileError(error, fallback: .recordingFailed)
    }
  }

  private func publish(
    _ samples: [Float],
    frames: Int,
    pace: inout MeterPace,
    meter: AsyncStream<AudioEvent>.Continuation
  ) {
    guard !samples.isEmpty else {
      return
    }

    let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(samples.count)
    let decibels = 10 * log10(max(power, 0.000_001))
    let level = min(max((decibels + 60) / 60, 0), 1)
    onSamples(samples)
    guard let peak = pace.peak(adding: level, at: frames) else {
      return
    }

    meter.yield(.progress(duration: time(at: frames), level: peak))
  }

  private func time(at frames: Int) -> TimeInterval {
    Double(previousFrames + frames) / AudioSegment.sampleRate
  }
}

/// Hardware delivers a buffer every few milliseconds. The panel needs thirty readings a second.
private struct MeterPace {
  private static let framesPerReading = Int(AudioSegment.sampleRate / 30)
  private var reportedFrames: Int?
  private var loudest: Float = 0

  mutating func peak(adding level: Float, at frames: Int) -> Float? {
    loudest = max(loudest, level)
    if let reportedFrames, frames < reportedFrames + Self.framesPerReading {
      return nil
    }

    defer { loudest = 0 }
    reportedFrames = frames
    return loudest
  }

  /// The counter must end on the exact length of the take.
  func remainder(at frames: Int) -> Float? {
    frames > (reportedFrames ?? 0) ? loudest : nil
  }
}
