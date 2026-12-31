import AVFAudio
import CoreAudioTypes
import Darwin
import Foundation
import Testing
import VoiceComposerAudioIO

@testable import VoiceComposerDictation

struct InputRingTests {
  @Test(arguments: [true, false])
  func mixesInterleavedAndPlanarStereo(interleaved: Bool) throws {
    // given
    let ring = VCInputRing(channelCount: 2)
    let format = try #require(
      AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 48_000,
        channels: 2,
        interleaved: interleaved
      )
    )
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 3))
    buffer.frameLength = 3
    let data = try #require(buffer.floatChannelData)
    if interleaved {
      data[0].update(from: [0.25, 0.75, -0.75, -0.25, 1, -1], count: 6)
    } else {
      data[0].update(from: [0.25, -0.75, 1], count: 3)
      data[1].update(from: [0.75, -0.25, -1], count: 3)
    }

    // when
    enqueue(buffer, into: ring, start: 100)
    data[0].update(repeating: 0, count: 3)
    var samples = [Float](repeating: 0, count: 3)
    let packet = ring.read(into: &samples, capacity: 3)

    // then
    #expect(packet.status == .samples)
    #expect(packet.frames == 3)
    #expect(samples == [0.5, -0.5, 0])
  }

  @Test(.timeLimit(.minutes(1)))
  func pauseDrainsEarlierTimestampsAndTrimsAtTheBoundary() async throws {
    // given
    let ring = VCInputRing(channelCount: 1)
    let live = LiveInput()
    let (stream, output) = AsyncThrowingStream<[Float], Error>.makeStream()
    try live.start(ring, rate: 48_000, output: output)

    let start = mach_absolute_time()
    let first = try mono(frames: 480, value: 0.25)
    let second = try mono(frames: 480, value: 0.5)
    let third = try mono(frames: 480, value: 0.75)
    let middle = start + AVAudioTime.hostTime(forSeconds: 0.01)
    let cutoff = start + AVAudioTime.hostTime(forSeconds: 0.015_005)
    enqueue(first, into: ring, start: start)

    // when
    #expect(live.pause(reason: nil, at: cutoff))
    enqueue(second, into: ring, start: middle, frame: 480)
    enqueue(third, into: ring, start: start + AVAudioTime.hostTime(forSeconds: 0.02), frame: 960)
    ring.close()
    var samples: [Float] = []
    for try await chunk in stream {
      samples.append(contentsOf: chunk)
    }

    // then
    let timing = try #require(live.timing)
    #expect(timing.count == 2)
    #expect(timing.hostTime == middle)
    #expect(timing.frames == 240)
    #expect(timing.totalFrames == 720)
    #expect(timing.trimmedFrames == 720)
    #expect(timing.discontinuities == 0)
    #expect(samples == [Float](repeating: 0.25, count: 480) + [Float](repeating: 0.5, count: 240))
  }

  @Test
  func overflowNeverOverwritesUnreadData() throws {
    // given
    let ring = VCInputRing(channelCount: 1)
    let full = try mono(frames: Int(VCInputFrameCapacity), value: 0.25)
    let extra = try mono(frames: 1, value: 0.75)
    var samples = [Float](repeating: 0, count: Int(VCInputFrameCapacity))

    // when
    enqueue(full, into: ring, start: 100)
    enqueue(extra, into: ring, start: 200)
    let first = ring.read(into: &samples, capacity: UInt32(VCInputFrameCapacity))
    let last = ring.read(into: &samples, capacity: UInt32(VCInputFrameCapacity))

    // then
    #expect(first.status == .samples)
    #expect(first.frames == UInt32(VCInputFrameCapacity))
    #expect(samples.allSatisfy { $0 == 0.25 })
    #expect(last.status == .overflow)
  }

  @Test
  func missingHostTimestampStopsIntake() throws {
    // given
    let ring = VCInputRing(channelCount: 1)
    let buffer = try mono(frames: 480, value: 0.25)
    var missingTime = AudioTimeStamp()
    var samples = [Float](repeating: 0, count: 480)

    // when
    _ = ring.receiver(&missingTime, buffer.frameLength, buffer.audioBufferList)
    enqueue(buffer, into: ring, start: 1000)

    // then
    let packet = ring.read(into: &samples, capacity: 480)
    #expect(packet.status == .invalid)
  }

  @Test(.timeLimit(.minutes(1)))
  func sampleTimeGapKeepsTheAvailablePrefixAndReportsFailure() async throws {
    // given
    let ring = VCInputRing(channelCount: 1)
    let live = LiveInput()
    let (stream, output) = AsyncThrowingStream<[Float], Error>.makeStream()
    let buffer = try mono(frames: 480, value: 0.25)
    let start = mach_absolute_time()
    try live.start(ring, rate: 48_000, output: output)

    // when
    enqueue(buffer, into: ring, start: start)
    enqueue(buffer, into: ring, start: start + AVAudioTime.hostTime(forSeconds: 0.02), frame: 960)
    _ = live.pause(reason: nil, at: start + AVAudioTime.hostTime(forSeconds: 0.04))
    ring.close()

    // then
    var delivered = 0
    do {
      for try await chunk in stream {
        delivered += chunk.count
      }

      Issue.record("A discontinuous recording was marked complete")
    } catch let error as VoiceComposerError {
      #expect(error == .recordingFailed)
    }

    #expect(delivered == 960)
    #expect(live.timing?.discontinuities == 1)
  }

  @Test(
    .timeLimit(.minutes(1)),
    arguments: [
      (480, VoiceComposerError.recordingLimitReached),
      (720, VoiceComposerError.recordingFailed),
    ]
  )
  func gapBeforeTheDurationLimitMakesCaptureIncomplete(
    frameLimit: Int,
    expected: VoiceComposerError
  ) async throws {
    // given
    let ring = VCInputRing(channelCount: 1)
    let input = MicrophoneInput()
    let rate = 24_000.0
    try input.start(ring, rate: rate)

    let start = mach_absolute_time()
    let buffer = try mono(frames: 480, value: 0.25)
    let capture = AudioCapture(
      input: input,
      sampleRate: rate,
      remainingFrames: frameLimit,
      draft: nil,
      onSamples: { _ in }
    )

    // The first packet ends at frame 480. The next packet skips 480 frames.
    enqueue(buffer, into: ring, start: start)
    enqueue(buffer, into: ring, start: start + AVAudioTime.hostTime(forSeconds: 0.04), frame: 960)
    _ = input.live.pause(reason: nil, at: start + AVAudioTime.hostTime(forSeconds: 0.07))
    ring.close()
    let first = try await input.firstChunk()

    // when
    let result = await capture.record(first: first) { _ in }

    // then
    #expect(result.error == expected)
    #expect(result.frames == frameLimit)
  }

  @Test(
    .timeLimit(.minutes(1)),
    arguments: [
      (2400, VoiceComposerError.recordingLimitReached),
      (2401, VoiceComposerError.recordingFailed),
    ]
  )
  func failedPacketAfterAFullTakeDoesNotInvalidateResampledAudio(
    frameLimit: Int,
    expected: VoiceComposerError
  ) async throws {
    // given
    let ring = VCInputRing(channelCount: 1)
    let input = MicrophoneInput()
    try input.start(ring, rate: 48_000)

    let packet = try mono(frames: 4800, value: 0.25)
    let capture = AudioCapture(
      input: input,
      sampleRate: 48_000,
      remainingFrames: frameLimit,
      draft: CaptureDraft(frames: 0, workspace: nil, append: { _ in }),
      onSamples: { _ in }
    )

    let start = mach_absolute_time()
    enqueue(packet, into: ring, start: start)
    var missingTime = AudioTimeStamp()
    _ = ring.receiver(&missingTime, packet.frameLength, packet.audioBufferList)
    _ = input.live.pause(reason: nil, at: start + AVAudioTime.hostTime(forSeconds: 0.11))
    ring.close()
    let first = try await input.firstChunk()

    // when
    let result = await capture.record(first: first) { _ in }

    // then
    #expect(result.segment?.frames == 2400)
    #expect(result.error == expected)
  }

  @Test
  func retainedReceiverCannotPublishAfterClosure() throws {
    // given
    var owner: VCInputRing? = VCInputRing(channelCount: 1)
    weak var weakOwner: VCInputRing?
    weakOwner = owner
    let receiver = try #require(owner?.receiver)
    let buffer = try mono(frames: 480, value: 0.5)
    var samples = [Float](repeating: 0, count: 480)

    // when
    owner?.close()
    owner = nil
    var time = stamp(start: 100)
    let status = receiver(&time, 480, buffer.audioBufferList)

    // then
    #expect(status == 0)
    try withExtendedLifetime(receiver) {
      let retained = try #require(weakOwner)
      #expect(retained.read(into: &samples, capacity: 480).status == .finished)
    }
  }

  @Test
  func sinkNodeRetainsItsBufferUntilDetachedAndReleased() {
    // given
    weak var weakRing: VCInputRing?

    // when
    autoreleasepool {
      var ring: VCInputRing? = VCInputRing(channelCount: 1)
      weakRing = ring
      let node = ring?.makeSinkNode()
      ring = nil
      withExtendedLifetime(node) {
        #expect(weakRing != nil)
      }
    }

    // then
    #expect(weakRing == nil)
  }
}

// MARK: - Input packets

extension InputRingTests {
  private func mono(frames: Int, value: Float) throws -> AVAudioPCMBuffer {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(frames)))
    buffer.frameLength = UInt32(frames)

    let data = try #require(buffer.floatChannelData?.pointee)
    data.update(repeating: value, count: frames)
    return buffer
  }

  private func stamp(start: UInt64, frame: Double = 0) -> AudioTimeStamp {
    var time = AudioTimeStamp()
    time.mHostTime = start
    time.mSampleTime = frame
    time.mFlags = [.hostTimeValid, .sampleTimeValid]
    return time
  }

  private func enqueue(
    _ buffer: AVAudioPCMBuffer,
    into ring: VCInputRing,
    start: UInt64,
    frame: Double = 0
  ) {
    var time = stamp(start: start, frame: frame)
    let status = ring.receiver(&time, buffer.frameLength, buffer.audioBufferList)
    #expect(status == 0)
  }
}
