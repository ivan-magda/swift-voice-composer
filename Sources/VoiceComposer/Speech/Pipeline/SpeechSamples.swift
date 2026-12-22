import AVFAudio
import Speech

enum SpeechSamples {
  static func format() throws -> AVAudioFormat {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1) else {
      throw SpeechFailure.failed
    }

    return format
  }

  static func buffer(_ samples: [Float], format: AVAudioFormat) throws -> AVAudioPCMBuffer {
    let frames = AVAudioFrameCount(samples.count)
    guard let audio = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
      let channel = audio.floatChannelData?[0]
    else {
      throw SpeechFailure.failed
    }

    audio.frameLength = frames
    channel.update(from: samples, count: samples.count)
    return audio
  }
}

/// Pulling buffers as the analyzer consumes them avoids a second backlog of converted PCM.
@available(iOS 26, macOS 26, macCatalyst 26, *)
struct AnalyzerAudio: AsyncSequence, Sendable {
  let samples: SpeechPipeline.Samples
  let format: AVAudioFormat

  func makeAsyncIterator() -> Iterator {
    Iterator(source: samples.makeAsyncIterator(), format: format)
  }

  struct Iterator: AsyncIteratorProtocol {
    let format: AVAudioFormat
    private var source: SpeechPipeline.Samples.Iterator
    private var converter: AVAudioConverter?
    private var atEnd = false

    init(source: SpeechPipeline.Samples.Iterator, format: AVAudioFormat) {
      self.source = source
      self.format = format
    }

    mutating func next() async throws -> AnalyzerInput? {
      let converter = try audioConverter()

      while !atEnd {
        let chunk = try await source.next(isolation: #isolation)
        try Task.checkCancellation()
        atEnd = chunk == nil

        // A final end-of-stream call drains samples held by the resampling filter.
        let input = try chunk.map { try SpeechSamples.buffer($0, format: converter.inputFormat) }
        let output = try convert(input, using: converter)
        if output.frameLength > 0 {
          return AnalyzerInput(buffer: output)
        }
      }

      return nil
    }
  }
}

// MARK: - Sample rate conversion

@available(iOS 26, macOS 26, macCatalyst 26, *)
extension AnalyzerAudio.Iterator {
  private mutating func audioConverter() throws -> AVAudioConverter {
    if let converter {
      return converter
    }

    guard let converter = try AVAudioConverter(from: SpeechSamples.format(), to: format) else {
      throw SpeechFailure.failed
    }

    self.converter = converter
    return converter
  }

  private func convert(
    _ input: AVAudioPCMBuffer?,
    using converter: AVAudioConverter
  ) throws -> AVAudioPCMBuffer {
    let ratio = format.sampleRate / converter.inputFormat.sampleRate
    let frames = Double(input?.frameLength ?? 0) * ratio
    let capacity = AVAudioFrameCount(frames.rounded(.up)) + 512
    guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
      throw SpeechFailure.failed
    }

    var pending = input
    let status = converter.convert(to: output, error: nil) { _, status in
      guard let buffer = pending else {
        status.pointee = input == nil ? .endOfStream : .noDataNow
        return nil
      }

      pending = nil
      status.pointee = .haveData
      return buffer
    }

    guard status != .error, pending == nil else {
      throw SpeechFailure.failed
    }

    return output
  }
}
