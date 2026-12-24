import AVFAudio
import AudioToolbox
import Foundation
import Testing

@testable import VoiceComposer

struct AudioFileTests {
  @Test
  func exportJoinsResampledTakesWithoutSilenceOrLostTails() async throws {
    // given
    let workspace = try AudioWorkspace()
    let first = try tone(frequency: 440, rate: 44_100, in: workspace)
    let second = try tone(frequency: 880, rate: 48_000, in: workspace)

    // when
    let output = try await AudioExport.encode([first, second])

    // then
    #expect(output.recording.duration == 2)
    try withExtendedLifetime(output) {
      let reader = try AVAudioFile(forReading: output.recording.fileURL)
      #expect(reader.fileFormat.streamDescription.pointee.mFormatID == kAudioFormatMPEG4AAC)
      #expect(reader.length == 48_000)

      let buffer = try #require(
        AVAudioPCMBuffer(pcmFormat: reader.processingFormat, frameCapacity: 48_000)
      )
      try reader.read(into: buffer, frameCount: 48_000)
      try #require(buffer.frameLength == 48_000)
      let channel = try #require(buffer.floatChannelData?.pointee)
      let samples = UnsafeBufferPointer(start: channel, count: 48_000)

      // Count positive crossings in a tenth of a second away from either boundary.
      #expect((43...45).contains(risingCrossings(in: samples[6000..<8400])))
      #expect((87...89).contains(risingCrossings(in: samples[30_000..<32_400])))

      // One millisecond per window. Quieter than this threshold would be an audible gap.
      for offset in stride(from: 23_040, to: 24_960, by: 24) {
        let samples = samples[offset..<(offset + 24)]
        let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / 24
        try #require(power > 0.025 * 0.025)
      }
    }
  }

  @Test
  @MainActor
  func exportedFileSurvivesClosingTheDraftUntilTheReceiverReleasesIt() async throws {
    // given
    let segment = try tone(frequency: 440, rate: 24_000, in: AudioWorkspace())
    let draft = DraftAudio(segments: [segment])
    var output: AudioExport? = try await draft.export()
    let url = try #require(output?.recording.fileURL)

    // when
    draft.discard()
    #expect(FileManager.default.fileExists(atPath: url.path))
    output = nil

    // then
    #expect(!FileManager.default.fileExists(atPath: url.path))
  }

  @Test
  func limitTrimsOnlyTheLastChunk() throws {
    // given
    let writer = try SegmentWriter(
      workspace: AudioWorkspace(),
      sampleRate: 24_000,
      maximumFrames: 100
    )

    // when
    let start = try writer.append([Float](repeating: 0.2, count: 80))
    let end = try writer.append([Float](repeating: 0.3, count: 80))
    let segment = try #require(try writer.close())

    // then
    #expect(start.count == 80)
    #expect(end.count == 20)
    #expect(writer.reachedLimit)
    #expect(try segment.open().length == 100)
  }

  /// The file ends before the frames the writer has already counted, as on a full disk.
  @Test
  func aRefusedWriteKeepsTheReadableBeginning() throws {
    // given
    let writer = try SegmentWriter(
      workspace: AudioWorkspace(),
      sampleRate: AudioSegment.sampleRate,
      maximumFrames: 4_800_000
    )

    // when
    // Far above any other file in this process, which shares the limit.
    try withFileSizeLimit(4_000_000) {
      let second = [Float](repeating: 0.2, count: 24_000)
      let refusal = #expect(throws: (any Error).self) {
        while !writer.reachedLimit {
          _ = try writer.append(second)
        }
      }

      let reported = refusal.map { audioFileError($0, fallback: .recordingFailed) }
      #expect(reported == .insufficientStorage)
    }

    let segment = try #require(try writer.close())

    // then
    #expect(segment.duration > 80)
    #expect(segment.frames < writer.frames)
    #expect(try segment.open().length == segment.frames)
  }
}

// MARK: - Refused writes

extension AudioFileTests {
  private func withFileSizeLimit(_ bytes: rlim_t, perform body: () throws -> Void) throws {
    var previous = rlimit()
    try #require(getrlimit(RLIMIT_FSIZE, &previous) == 0)
    let handler = signal(SIGXFSZ, SIG_IGN)
    var limited = previous
    limited.rlim_cur = bytes
    try #require(setrlimit(RLIMIT_FSIZE, &limited) == 0)

    defer {
      setrlimit(RLIMIT_FSIZE, &previous)
      signal(SIGXFSZ, handler)
    }

    try body()
  }
}

// MARK: - Synthetic speech substitute

extension AudioFileTests {
  private func risingCrossings(in samples: Slice<UnsafeBufferPointer<Float>>) -> Int {
    zip(samples, samples.dropFirst()).reduce(0) { total, pair in
      pair.0 <= 0 && pair.1 > 0 ? total + 1 : total
    }
  }

  private func tone(
    frequency: Double,
    rate: Int,
    in workspace: AudioWorkspace
  ) throws -> AudioSegment {
    let writer = try SegmentWriter(
      workspace: workspace,
      sampleRate: Double(rate),
      maximumFrames: 96_000
    )

    let phase = 2 * Double.pi * frequency / Double(rate)
    for start in stride(from: 0, to: rate, by: 1024) {
      let samples = (start..<min(start + 1024, rate)).map { frame in
        Float(0.5 * sin(Double(frame) * phase))
      }

      _ = try writer.append(samples)
    }

    _ = try writer.flush()
    return try #require(try writer.close())
  }
}
