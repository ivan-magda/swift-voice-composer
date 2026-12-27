import AVFAudio
import CoreMedia
import Speech
import Testing

@testable import VoiceComposer

struct SpeechPipelineTests {
  @Test
  func audioCapturedDuringModelPreparationIsDrainedBeforeFinalizing() async throws {
    // given
    let (loaded, model) = AsyncStream.makeStream(of: Bool.self)
    let speech = SpeechPipeline { samples, progress in
      _ = await loaded.first(where: { $0 })
      await progress.ready()

      var frames: [Float] = []
      for await chunk in samples {
        frames.append(contentsOf: chunk)
      }

      #expect(frames == [0.25, 0.5, -0.5])
      await progress.update("У метро")
    }

    // when
    speech.append([0.25, 0.5])
    speech.append([-0.5])
    speech.finish()
    model.yield(true)

    // then
    let events = await speech.events.reduce(into: []) { $0.append($1) }
    #expect(events.last == .final("У метро"))
  }

  @Test
  func aDownloadReportsOnlyWholePercentsThatGrow() async throws {
    // given
    let download = Progress(totalUnitCount: 1_000)
    let (events, output) = AsyncStream.makeStream(of: SpeechEvent.self)
    let (readings, clock) = AsyncStream.makeStream(of: Int64.self)
    let (reads, finished) = AsyncStream.makeStream(of: Void.self)

    for units in [404, 408, 300, 1_000] {
      clock.yield(Int64(units))
    }

    clock.finish()

    // when
    try await SpeechProgress(output: output).followDownload(of: download) {
      guard let units = await readings.first(where: { @Sendable _ in true }) else {
        finished.finish()
        return try await Task.sleep(for: .seconds(3_600))
      }

      download.completedUnitCount = units
    } install: {
      for await _ in reads {}
    }
    output.finish()

    // then
    let reported = await events.reduce(into: []) { $0.append($1) }
    // The whole model has arrived before it is installed, so only the end may say a hundred.
    #expect(reported == [0, 40, 99, 100].map(SpeechEvent.downloadingModel))
  }

  @Test
  func aWholeRecordingWaitsForTheModel() async {
    // given
    let (loaded, model) = AsyncStream.makeStream(of: Bool.self)
    let speech = SpeechPipeline { samples, progress in
      _ = await loaded.first(where: { $0 })

      var packets = 0
      for await _ in samples {
        packets += 1
      }

      await progress.update("\(packets)")
    }

    // when
    // Five minutes, the longest recording by default, in packets of a tenth of a second.
    for _ in 0..<3_000 {
      speech.append([0])
    }

    speech.finish()
    model.yield(true)

    // then
    let events = await speech.events.reduce(into: []) { $0.append($1) }
    #expect(events.last == .final("3000"))
  }

  @Test
  func cancellingWhileWaitingForAudioProducesNoTerminalTextOrError() async throws {
    // given
    let speech = SpeechPipeline { samples, progress in
      await progress.ready()
      for await _ in samples {
        await progress.update("Hello")
      }

      throw SpeechFailure.failed
    }

    var events = speech.events.makeAsyncIterator()
    try #require(await events.next() == .ready)

    // when
    speech.cancel()

    // then
    #expect(await events.next() == nil)
  }

  @available(iOS 26, macOS 26, macCatalyst 26, *)
  @Test(arguments: [8_000, 16_000])
  func resamplingDrainsTheFilterTail(rate: Int) async throws {
    // given
    let format = try #require(
      AVAudioFormat(
        commonFormat: .pcmFormatInt16,
        sampleRate: Double(rate),
        channels: 1,
        interleaved: false
      )
    )
    let (samples, input) = SpeechPipeline.Samples.makeStream()
    let audio = AnalyzerAudio(samples: samples, format: format)

    // when
    for _ in 0..<23 {
      input.yield(Array(repeating: 0.5, count: 1_013))
    }

    input.yield(Array(repeating: 0.5, count: 701))
    input.finish()

    var duration = 0.0
    for try await frame in audio {
      duration += seconds(in: frame)
    }

    // then
    #expect(abs(duration - 1) < 0.000_001)
  }
}

// MARK: - Buffer duration

extension SpeechPipelineTests {
  @available(iOS 26, macOS 26, macCatalyst 26, *)
  private func seconds(in frame: AnalyzerInput) -> Double {
    #if compiler(>=6.4)
      if #available(iOS 27, macOS 27, macCatalyst 27, *) {
        return frame.bufferDuration.seconds
      }
    #endif

    return Double(frame.buffer.frameLength) / frame.buffer.format.sampleRate
  }
}
