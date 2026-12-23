import AVFAudio
import AudioToolbox
import Foundation

/// Keep this value alive across the host's async acceptance of the recording.
struct AudioExport: Sendable {
  private let file: AudioScratchFile
  let recording: VoiceRecording

  @concurrent
  static func encode(_ segments: [AudioSegment]) async throws -> AudioExport {
    guard let workspace = segments.first?.file.workspace else {
      throw VoiceComposerError.exportFailed
    }

    let frames = segments.reduce(0) { $0 + $1.frames }
    let file = AudioScratchFile(in: workspace, format: "m4a")

    do {
      try autoreleasepool {
        try write(segments, to: file.url)
      }

      let audio = try AVAudioFile(forReading: file.url)
      guard audio.length == frames else {
        throw VoiceComposerError.exportFailed
      }
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      throw audioFileError(error, fallback: .exportFailed)
    }

    let recording = VoiceRecording(
      fileURL: file.url,
      duration: Double(frames) / AudioSegment.sampleRate
    )
    return AudioExport(file: file, recording: recording)
  }
}

// MARK: - AAC encoding

extension AudioExport {
  private static func write(_ segments: [AudioSegment], to url: URL) throws {
    let destination = try AVAudioFile(
      forWriting: url,
      settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVNumberOfChannelsKey: 1,
        AVSampleRateKey: AudioSegment.sampleRate,
        AVEncoderBitRateKey: 64_000,
      ]
    )

    guard
      let buffer = AVAudioPCMBuffer(
        pcmFormat: destination.processingFormat,
        frameCapacity: 8192
      )
    else {
      throw VoiceComposerError.exportFailed
    }

    // One encoder spans every take so there is no AAC priming between phrases.
    for segment in segments {
      let input = try segment.open()
      var remaining = segment.frames

      while remaining > 0 {
        try Task.checkCancellation()

        let count = min(remaining, Int(buffer.frameCapacity))
        try input.read(into: buffer, frameCount: AVAudioFrameCount(count))
        guard buffer.frameLength == count else {
          throw VoiceComposerError.exportFailed
        }

        try destination.write(from: buffer)
        remaining -= count
      }
    }

    if #available(iOS 18, macOS 15, macCatalyst 18, *) {
      destination.close()
    }
  }
}
