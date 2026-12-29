import AVFAudio
import AudioToolbox
import Foundation

/// Closed PCM, in the same sample clock for every input route.
struct AudioSegment: Sendable {
  static let sampleRate = PCMWriter.sampleRate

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

/// One file per take. Reopening a saved segment for writing would truncate it.
final class SegmentFile {
  private let destination: AudioScratchFile
  private var file: AVAudioFile?

  init(workspace: AudioWorkspace) throws {
    destination = AudioScratchFile(in: workspace, format: "caf")
    file = try AVAudioFile(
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
  }

  func write(_ buffer: AVAudioPCMBuffer) throws {
    guard let file else {
      throw VoiceComposerError.recordingFailed
    }

    try file.write(from: buffer)
  }

  func close(frames: Int) throws -> AudioSegment? {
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
