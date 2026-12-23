import AVFAudio
import AudioToolbox
import Foundation

/// Closed PCM, in the same sample clock for every input route.
struct AudioSegment: Sendable {
  static let sampleRate = 24_000.0

  let file: AudioScratchFile
  let frames: Int

  var duration: TimeInterval {
    Double(frames) / Self.sampleRate
  }

  func open() throws -> AVAudioFile {
    let source = try AVAudioFile(forReading: file.url)
    guard source.processingFormat.sampleRate == Self.sampleRate,
      source.processingFormat.channelCount == 1,
      source.length == frames
    else {
      throw CocoaError(.fileReadCorruptFile)
    }

    return source
  }
}

/// One writer per attempt. Opening a previous segment for writing would truncate it.
final class SegmentWriter {
  private let destination: AudioScratchFile
  private let limit: Int
  private var file: AVAudioFile?
  private var converter: AVAudioConverter?
  private(set) var frames = 0

  var reachedLimit: Bool {
    frames == limit
  }

  init(workspace: AudioWorkspace, sampleRate: Double, maximumFrames: Int) throws {
    guard maximumFrames > 0 else {
      throw VoiceComposerError.recordingLimitReached
    }

    guard sampleRate > 0, sampleRate.isFinite,
      let inputFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
    else {
      throw VoiceComposerError.audioInputUnavailable
    }

    limit = maximumFrames
    destination = AudioScratchFile(in: workspace, format: "caf")
    let file = try AVAudioFile(
      forWriting: destination.url,
      settings: [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: AudioSegment.sampleRate,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
      ]
    )
    self.file = file

    if inputFormat.sampleRate != AudioSegment.sampleRate {
      guard let converter = AVAudioConverter(from: inputFormat, to: file.processingFormat) else {
        throw VoiceComposerError.audioInputUnavailable
      }

      self.converter = converter
    }
  }

  /// Returns the same mono frames for speech and the waveform that were accepted by the file.
  func append(_ samples: [Float]) throws -> [Float] {
    guard !samples.isEmpty, !reachedLimit, let file else {
      return []
    }

    let format = converter?.inputFormat ?? file.processingFormat
    let input = try makeBuffer(format: format, frames: samples.count)
    guard let channel = input.floatChannelData?.pointee else {
      throw VoiceComposerError.recordingFailed
    }

    channel.update(from: samples, count: samples.count)
    input.frameLength = AVAudioFrameCount(samples.count)

    if let converter {
      return try convert(input, using: converter)
    }

    return try write(input)
  }

  func flush() throws -> [Float] {
    guard let converter, !reachedLimit else {
      return []
    }

    return try convert(nil, using: converter)
  }

  func close() throws -> AudioSegment? {
    if #available(iOS 18, macOS 15, macCatalyst 18, *) {
      file?.close()
    }

    file = nil

    guard frames > 0 else {
      return nil
    }

    // A full disk can leave the file shorter than the writes it accepted. Keep what is there.
    let recorded = try AVAudioFile(forReading: destination.url).length
    let segment = AudioSegment(file: destination, frames: min(frames, Int(recorded)))
    guard segment.frames > 0 else {
      return nil
    }

    _ = try segment.open()
    return segment
  }
}

// MARK: - Sample rate conversion

extension SegmentWriter {
  private func makeBuffer(format: AVAudioFormat, frames: Int) throws -> AVAudioPCMBuffer {
    guard
      let buffer = AVAudioPCMBuffer(
        pcmFormat: format,
        frameCapacity: AVAudioFrameCount(frames)
      )
    else {
      throw VoiceComposerError.recordingFailed
    }

    return buffer
  }

  private func convert(
    _ input: AVAudioPCMBuffer?,
    using converter: AVAudioConverter
  ) throws -> [Float] {
    let output = try makeBuffer(format: converter.outputFormat, frames: 8192)
    var available = input
    var samples: [Float] = []

    repeat {
      var error: NSError?
      let result = converter.convert(to: output, error: &error) { _, status in
        if let chunk = available {
          available = nil
          status.pointee = .haveData
          return chunk
        }

        // Pause drains the converter, including its lookahead for the final syllable.
        status.pointee = input == nil ? .endOfStream : .noDataNow
        return nil
      }

      guard result != .error else {
        throw VoiceComposerError.recordingFailed
      }

      samples.append(contentsOf: try write(output))
      if result != .haveData || output.frameLength == 0 {
        break
      }
    } while !reachedLimit

    return samples
  }

  private func write(_ buffer: AVAudioPCMBuffer) throws -> [Float] {
    guard let file, let channel = buffer.floatChannelData?.pointee else {
      throw VoiceComposerError.recordingFailed
    }

    let count = min(limit - frames, Int(buffer.frameLength))
    guard count > 0 else {
      return []
    }

    buffer.frameLength = AVAudioFrameCount(count)
    try file.write(from: buffer)
    frames += count

    return Array(UnsafeBufferPointer(start: channel, count: count))
  }
}
