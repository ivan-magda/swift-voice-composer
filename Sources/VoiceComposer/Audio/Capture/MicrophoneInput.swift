import AVFAudio
import Foundation

/// Live capture comes from the sink. Manual rendering supports taps but not sink nodes.
struct MicrophoneInput: Sendable {
  private let channel = AsyncThrowingStream<[Float], Error>.makeStream(
    bufferingPolicy: .bufferingOldest(24)
  )

  let live = LiveInput()

  func attachSink(to engine: AVAudioEngine) throws -> InputSink {
    let sink = try InputSink(engine: engine)
    try live.start(sink.ring, rate: sink.rate, output: channel.continuation)
    return sink
  }

  var chunks: AsyncThrowingStream<[Float], Error> {
    channel.stream
  }

  func install(on input: AVAudioInputNode) throws -> Double {
    let hardware = input.inputFormat(forBus: 0)
    let format = input.outputFormat(forBus: 0)
    guard hardware.sampleRate > 0, hardware.channelCount > 0,
      format.sampleRate > 0, format.channelCount > 0, format.commonFormat == .pcmFormatFloat32
    else {
      throw VoiceComposerError.audioInputUnavailable
    }

    let rate = format.sampleRate
    let size = AVAudioFrameCount(rate / 10)
    #if compiler(>=6.4)
      if #available(iOS 27, macOS 27, macCatalyst 27, *) {
        try input.installAudioTap(onBus: 0, bufferSize: size, format: nil) { buffer, _ in
          self.receive(AVAudioPCMBuffer(copying: buffer), sampleRate: rate)
        }
        return rate
      }
    #endif

    input.installTap(onBus: 0, bufferSize: size, format: nil) { @Sendable buffer, _ in
      self.receive(buffer, sampleRate: rate)
    }
    return rate
  }

  /// Do not show a recording indicator until the input has actually produced samples.
  /// The deadline ends only the wait. Sound that has already arrived keeps its channel open.
  func firstChunk() async throws -> [Float] {
    try await withThrowingTaskGroup(of: [Float].self) { group in
      defer { group.cancelAll() }

      group.addTask {
        guard let samples = try await chunks.first(where: { _ in true }) else {
          throw CancellationError()
        }

        return samples
      }
      group.addTask {
        try await Task.sleep(for: .seconds(5))
        throw VoiceComposerError.audioInputUnavailable
      }

      guard let samples = try await group.next() else {
        throw CancellationError()
      }

      return samples
    }
  }

  func finish(_ error: VoiceComposerError? = nil) {
    if !live.pause(error) {
      channel.continuation.finish(throwing: error)
    }
  }
}

// MARK: - Tap callback

extension MicrophoneInput {
  func receive(_ buffer: AVAudioPCMBuffer, sampleRate: Double) {
    guard buffer.format.sampleRate == sampleRate, let data = buffer.floatChannelData else {
      finish(.recordingInterrupted)
      return
    }

    let count = Int(buffer.frameLength)
    guard count > 0 else {
      return
    }

    let channels = Int(buffer.format.channelCount)
    let samples: [Float]
    if channels == 1 {
      samples = Array(UnsafeBufferPointer(start: data.pointee, count: count))
    } else {
      let stride = buffer.stride
      var mono = [Float](repeating: 0, count: count)
      for channel in 0..<channels {
        for frame in 0..<count {
          mono[frame] += data[channel][frame * stride] / Float(channels)
        }
      }
      samples = mono
    }

    if case .dropped = channel.continuation.yield(samples) {
      // A discontinuity must never look like a complete recording.
      finish(.recordingFailed)
    }
  }
}
