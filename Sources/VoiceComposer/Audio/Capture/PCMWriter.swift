import AVFAudio
import Foundation

/// Converts and limits one stream of mono samples. Only a draft supplies a workspace.
final class PCMWriter {
  static let sampleRate = RecordingLimit.sampleRate

  private let limit: Int
  private let inputFormat: AVAudioFormat
  private let segment: SegmentFile?
  private var converter: AVAudioConverter?
  private(set) var frames = 0

  var reachedLimit: Bool {
    frames == limit
  }

  init(workspace: AudioWorkspace?, sampleRate: Double, maximumFrames: Int) throws {
    guard maximumFrames > 0 else {
      throw VoiceComposerError.recordingLimitReached
    }

    guard sampleRate > 0, sampleRate.isFinite,
      let inputFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
    else {
      throw VoiceComposerError.audioInputUnavailable
    }

    self.inputFormat = inputFormat
    limit = maximumFrames
    if sampleRate != Self.sampleRate {
      guard let output = AVAudioFormat(standardFormatWithSampleRate: Self.sampleRate, channels: 1),
        let converter = AVAudioConverter(from: inputFormat, to: output)
      else {
        throw VoiceComposerError.audioInputUnavailable
      }

      self.converter = converter
    }

    segment = try workspace.map { try SegmentFile(workspace: $0) }
  }

  /// For drafts publish only frames the file accepted, so recognition matches playback.
  func append(_ samples: [Float]) throws -> [Float] {
    guard !samples.isEmpty, !reachedLimit else {
      return []
    }

    let input = try makeBuffer(format: inputFormat, frames: samples.count)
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
    try segment?.close(frames: frames)
  }
}

// MARK: - Sample rate conversion

extension PCMWriter {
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
    guard let channel = buffer.floatChannelData?.pointee else {
      throw VoiceComposerError.recordingFailed
    }

    let count = min(limit - frames, Int(buffer.frameLength))
    guard count > 0 else {
      return []
    }

    buffer.frameLength = AVAudioFrameCount(count)
    try segment?.write(buffer)
    frames += count

    return Array(UnsafeBufferPointer(start: channel, count: count))
  }
}
