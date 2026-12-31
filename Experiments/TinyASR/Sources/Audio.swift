import AVFAudio
import Foundation

@testable import VoiceComposerDictation

struct Clip {
  let name: String
  let language: String
  let locale: Locale
  let reference: String
  let samples: [Float]

  init(url: URL) throws {
    let base = url.deletingPathExtension()
    name = base.lastPathComponent
    language = String(name.prefix(while: { $0 != "-" }))
    switch language {
    case "ru":
      locale = Locale(identifier: "ru-RU")
    case "en":
      locale = Locale(identifier: "en-US")
    case "uk":
      locale = Locale(identifier: "uk-UA")
    default:
      throw ReplayError.invalidClip
    }

    reference = try String(contentsOf: base.appendingPathExtension("txt"), encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)

    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    guard !reference.isEmpty,
      format.channelCount == 1, format.sampleRate == 24_000,
      (1...720_000).contains(file.length),
      let buffer = AVAudioPCMBuffer(
        pcmFormat: format,
        frameCapacity: AVAudioFrameCount(file.length)
      )
    else {
      throw ReplayError.invalidClip
    }

    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0], buffer.frameLength == file.length else {
      throw ReplayError.invalidClip
    }

    samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
  }
}

struct TinyConverter {
  private let converter: AVAudioConverter

  init() throws {
    guard let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1),
      let converter = try AVAudioConverter(from: SpeechSamples.format(), to: format)
    else {
      throw ReplayError.conversionFailed
    }

    self.converter = converter
  }

  func convert(_ samples: [Float]?) throws -> [Float] {
    var pending = try samples.map {
      try SpeechSamples.buffer($0, format: converter.inputFormat)
    }
    guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: 4096),
      let channel = output.floatChannelData?[0]
    else {
      throw ReplayError.conversionFailed
    }

    var converted: [Float] = []
    while true {
      let status = converter.convert(to: output, error: nil) { _, status in
        if let input = pending {
          pending = nil
          status.pointee = .haveData
          return input
        }

        status.pointee = samples == nil ? .endOfStream : .noDataNow
        return nil
      }

      guard status != .error, pending == nil else {
        throw ReplayError.conversionFailed
      }

      for sample in UnsafeBufferPointer(start: channel, count: Int(output.frameLength)) {
        guard sample.isFinite else {
          throw ReplayError.invalidClip
        }

        converted.append(min(1, max(-1, sample)))
      }

      if status != .haveData {
        return converted
      }
    }
  }
}
