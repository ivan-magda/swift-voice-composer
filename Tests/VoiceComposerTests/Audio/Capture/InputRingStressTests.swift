import AVFAudio
import CoreAudioTypes
import Foundation
import Testing
import VoiceComposerAudioIO

@testable import VoiceComposerDictation

struct InputRingStressTests {
  @Test(.timeLimit(.minutes(1)))
  func closeNeverPublishesAPartialPacketOrResurrectsTheStream() async throws {
    for _ in 0..<16 {
      // given
      let ring = VCInputRing(channelCount: 1)
      let capacity = UInt32(VCInputFrameCapacity)
      let (ready, signal) = AsyncStream<Void>.makeStream()
      var samples = [Float](repeating: 0, count: Int(capacity))

      // when
      async let producer: Void = writeOnePacket(into: ring, signal: signal)
      _ = await ready.first { @Sendable _ in true }
      ring.close()
      let first = ring.read(into: &samples, capacity: capacity)
      try await producer
      let second = ring.read(into: &samples, capacity: capacity)

      // then
      if first.status == .waiting {
        #expect(second.status == .samples)
      } else {
        #expect(second.status == .finished)
      }

      if first.status == .samples || second.status == .samples {
        #expect(samples.allSatisfy { $0 == 0.25 })
      }

      #expect(ring.read(into: &samples, capacity: capacity).status == .finished)
    }
  }

  @Test(.timeLimit(.minutes(1)))
  func multipleWrapsPreservePacketAndSampleOrder() async throws {
    // given
    let ring = VCInputRing(channelCount: 1)
    let (acknowledgments, consumed) = AsyncStream<Void>.makeStream()
    defer { consumed.finish() }

    // when
    async let producer: Void = writePackets(into: ring, acknowledgments: acknowledgments)
    var buffer = [Float](repeating: 0, count: 257)
    var packetCount = 0

    while true {
      let packet = ring.read(into: &buffer, capacity: 257)
      if packet.status == .waiting {
        await Task.yield()
        continue
      }

      if packet.status == .finished {
        break
      }

      // then
      try #require(packet.status == .samples)
      try #require(packet.frames == 257)
      try #require(packet.hostTime == UInt64(packetCount + 1))
      let expected = Float(packetCount % 64) / 64
      try #require(buffer.allSatisfy { $0 == expected })

      packetCount += 1
      if packetCount.isMultiple(of: 200) {
        consumed.yield()
      }
    }

    try await producer
    #expect(packetCount == 4000)
  }
}

// MARK: - Paced synthetic I/O

extension InputRingStressTests {
  @concurrent
  private func writeOnePacket(
    into ring: VCInputRing,
    signal: AsyncStream<Void>.Continuation
  ) async throws {
    defer { signal.finish() }
    let capacity = UInt32(VCInputFrameCapacity)
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    let source = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity))
    source.frameLength = capacity
    let samples = try #require(source.floatChannelData?.pointee)
    samples.update(repeating: 0.25, count: Int(capacity))

    var time = AudioTimeStamp()
    time.mFlags = [.hostTimeValid]
    time.mHostTime = 1
    let send = ring.receiver
    signal.yield()
    _ = send(&time, capacity, source.audioBufferList)
  }

  @concurrent
  private func writePackets(
    into ring: VCInputRing,
    acknowledgments: AsyncStream<Void>
  ) async throws {
    defer { ring.close() }

    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    let source = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 257))
    source.frameLength = 257

    let samples = try #require(source.floatChannelData?.pointee)
    let send = ring.receiver
    var waiter = acknowledgments.makeAsyncIterator()

    for index in 0..<4000 {
      samples.update(repeating: Float(index % 64) / 64, count: 257)
      var time = AudioTimeStamp()
      time.mFlags = [.hostTimeValid]
      time.mHostTime = UInt64(index + 1)
      _ = send(&time, 257, source.audioBufferList)

      // Keep each burst below the physical capacity without sleeping.
      if (index + 1).isMultiple(of: 200) {
        guard await waiter.next() != nil else {
          return
        }
      }
    }
  }
}
