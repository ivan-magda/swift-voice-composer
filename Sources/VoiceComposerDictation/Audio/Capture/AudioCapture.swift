import Foundation

package enum AudioEvent: Sendable {
  case progress(duration: TimeInterval, level: Float)
  case stopped(duration: TimeInterval, complete: Bool, error: VoiceComposerError?)
}

/// Existing draft state for this take. Omit it for speech without a file or waveform.
struct CaptureDraft: Sendable {
  let frames: Int
  let workspace: AudioWorkspace?
  let append: @MainActor @Sendable (AudioSegment) -> Void
}

struct CaptureResult: Sendable {
  let frames: Int
  let segment: AudioSegment?
  let error: VoiceComposerError?

  var complete: Bool {
    switch error {
    case nil, .recordingLimitReached, .recordingInterrupted, .audioAccessDenied:
      return frames > 0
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
  let remainingFrames: Int
  let draft: CaptureDraft?
  let onSamples: @Sendable ([Float]) -> Void

  @concurrent
  func record(
    first: [Float],
    onEvent: @MainActor @Sendable (AudioEvent) -> Void
  ) async -> CaptureResult {
    guard draft != nil else {
      return await write(first, meter: nil)
    }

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
    meter: AsyncStream<AudioEvent>.Continuation?
  ) async -> CaptureResult {
    do {
      let workspace = try draft.map { try $0.workspace ?? AudioWorkspace() }
      let writer = try PCMWriter(
        workspace: workspace,
        sampleRate: sampleRate,
        maximumFrames: remainingFrames
      )

      var failure = await drain(first: first, into: writer, meter: meter)

      let segment = try writer.close()
      let accepted = draft == nil ? writer.frames : (segment?.frames ?? 0)
      if accepted < writer.frames {
        // The file services can also accept frames silently and never store them.
        failure = .insufficientStorage
      } else if accepted == 0 && failure == nil {
        failure = .recordingFailed
      }

      return CaptureResult(frames: accepted, segment: segment, error: failure)
    } catch {
      let failure = audioFileError(error, fallback: .recordingFailed)
      return CaptureResult(frames: 0, segment: nil, error: failure)
    }
  }
}

// MARK: - Buffer delivery

extension AudioCapture {
  private func drain(
    first: [Float],
    into writer: PCMWriter,
    meter: AsyncStream<AudioEvent>.Continuation?
  ) async -> VoiceComposerError? {
    do {
      try Task.checkCancellation()
      let samples = try writer.append(first)
      publish(samples, frames: writer.frames, meter: meter)

      var inputFailure: VoiceComposerError?
      var chunks = input.chunks.makeAsyncIterator()
      while !writer.reachedLimit {
        let chunk: [Float]
        do {
          guard let next = try await chunks.next() else {
            break
          }

          chunk = next
        } catch {
          inputFailure = audioFileError(error, fallback: .recordingFailed)
          break
        }

        let samples = try writer.append(chunk)
        publish(samples, frames: writer.frames, meter: meter)
      }

      // The converter may still hold enough valid frames to fill the entire take.
      let final = try writer.flush()
      publish(final, frames: writer.frames, meter: meter)
      guard writer.reachedLimit else {
        return inputFailure
      }

      let duration = Double(writer.frames) / PCMWriter.sampleRate
      return input.live.hasGap(before: duration) ? .recordingFailed : .recordingLimitReached
    } catch {
      return audioFileError(error, fallback: .recordingFailed)
    }
  }

  private func publish(
    _ samples: [Float],
    frames: Int,
    meter: AsyncStream<AudioEvent>.Continuation?
  ) {
    guard !samples.isEmpty else {
      return
    }

    onSamples(samples)

    guard let draft, let meter else {
      return
    }

    // A live packet lasts about 100 ms, longer than a syllable's attack.
    // Resampling makes the first one a few frames shorter.
    let windows = max(1, Int((Double(samples.count) * 30 / AudioSegment.sampleRate).rounded()))
    let start = draft.frames + frames - samples.count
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
