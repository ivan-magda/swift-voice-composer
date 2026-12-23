#if os(macOS)
  import AVFAudio
  import Foundation
  import Testing

  @testable import VoiceComposer

  /// Run with TEST_RUNNER_VOICE_COMPOSER_AUDIO_BENCHMARK=1 make test DESTINATION='platform=macOS'.
  struct AudioBenchmark {
    @Test(
      .enabled(if: ProcessInfo.processInfo.environment["VOICE_COMPOSER_AUDIO_BENCHMARK"] == "1")
    )
    func fiveMinuteExport() async throws {
      // given
      let workspace = try AudioWorkspace()
      let segments = try (0..<5).map { index in
        try oneMinute(index: index, workspace: workspace)
      }

      let pcmBytes = try segments.map { try byteCount(of: $0.file.url) }.reduce(0, +)

      for index in 1...3 {
        // when
        let start = ContinuousClock.now
        let output = try await AudioExport.encode(segments)
        let elapsed = start.duration(to: .now)

        // then
        #expect(output.recording.duration == 300)
        try withExtendedLifetime(output) {
          let url = output.recording.fileURL
          let audio = try AVAudioFile(forReading: url)
          let bytes = try byteCount(of: url)
          #expect(audio.length == 7_200_000)
          print("Export \(index), PCM \(pcmBytes) bytes, AAC/M4A \(bytes) bytes, \(elapsed)")
        }
      }
    }
  }

  // MARK: - Synthetic audio

  extension AudioBenchmark {
    private func oneMinute(index: Int, workspace: AudioWorkspace) throws -> AudioSegment {
      let rate = index.isMultiple(of: 2) ? 44_100 : 48_000
      let frequency = index.isMultiple(of: 2) ? 440.0 : 880.0
      let phase = 2 * Double.pi * frequency / Double(rate)
      let samples = (0..<(rate / 10)).map { Float(0.5 * sin(Double($0) * phase)) }
      let writer = try SegmentWriter(
        workspace: workspace,
        sampleRate: Double(rate),
        maximumFrames: 1_440_000
      )

      for _ in 0..<600 {
        _ = try writer.append(samples)
      }

      _ = try writer.flush()

      return try #require(try writer.close())
    }

    private func byteCount(of url: URL) throws -> Int {
      let resources = try url.resourceValues(forKeys: [.fileSizeKey])
      return try #require(resources.fileSize)
    }
  }
#endif
