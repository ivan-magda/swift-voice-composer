import AVFAudio
import Darwin
import Foundation
import VoiceComposerAudioIO
import os

struct InputSink {
  let ring: VCInputRing
  let rate: Double
  private let node: AVAudioSinkNode

  init(engine: AVAudioEngine) throws {
    let input = engine.inputNode
    let format = try input.captureFormat()

    rate = format.sampleRate
    ring = VCInputRing(channelCount: format.channelCount)
    node = ring.makeSinkNode()
    engine.attach(node)

    #if compiler(>=6.4)
      if #available(iOS 27, macOS 27, macCatalyst 27, *) {
        try engine.connectNode(input, to: node, format: format)
        return
      }
    #endif
    engine.connect(input, to: node, format: format)
  }

  func close(afterStopping engine: AVAudioEngine) {
    engine.detach(node)
    ring.close()
  }
}

/// Times refer to the final source packet, before conversion to the draft's sample rate.
struct CaptureTiming: Sendable {
  let sampleRate: Double
  var hostTime: UInt64 = 0
  var frames = 0
  var count = 0
  var totalFrames = 0
  var trimmedFrames = 0
  var discontinuities = 0
  var overflowed = false
}

struct LiveInput: Sendable {
  typealias Output = AsyncThrowingStream<[Float], Error>.Continuation

  // Only the stop caller and polling consumer touch this state. The I/O block runs C only.
  private struct State: Sendable {
    var active = false
    var cutoff: UInt64?
    var reason: VoiceComposerError?
    var timing: CaptureTiming?
    var firstGap: TimeInterval?
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  var timing: CaptureTiming? {
    state.withLock { $0.timing }
  }

  // The frame limit can end consumption before the stream delivers its final error.
  func hasGap(before duration: TimeInterval) -> Bool {
    state.withLock { state in
      guard let firstGap = state.firstGap else {
        return false
      }

      return firstGap < duration
    }
  }

  fileprivate func recordFirstGap(at duration: TimeInterval) {
    state.withLock { $0.firstGap = duration }
  }

  func start(_ ring: VCInputRing, rate: Double, output: Output) throws {
    try state.withLock { state in
      guard state.cutoff == nil, !state.active else {
        throw CancellationError()
      }

      state.active = true
    }

    Task { @concurrent in
      var reader = PacketReader(sampleRate: rate, output: output)
      let error = await reader.drain(ring, input: self)
      let timing = reader.timing
      let reason = state.withLock { state in
        state.timing = timing
        return error ?? state.reason
      }

      output.finish(throwing: reason)
    }
  }

  /// Freeze the capture boundary immediately. The stream stays open for pre-pause samples
  /// until the engine has stopped and the last callback has left the ring.
  func pause(reason: VoiceComposerError?, at hostTime: UInt64? = nil) -> Bool {
    state.withLock { state in
      if state.cutoff == nil {
        state.cutoff = hostTime ?? mach_absolute_time()
        state.reason = reason
      }

      return state.active
    }
  }

  fileprivate func acceptedFrames(_ packet: VCInputPacket, rate: Double) async -> Int {
    while true {
      let (time, paused) = state.withLock { state in
        (state.cutoff ?? mach_absolute_time(), state.cutoff != nil)
      }

      let elapsed = time > packet.hostTime ? time - packet.hostTime : 0
      let frames = AVAudioTime.seconds(forHostTime: elapsed) * rate
      if frames >= Double(packet.frames) {
        return Int(packet.frames)
      }

      if paused {
        return Int(frames.rounded(.down))
      }

      // A future timestamp must not make post-pause audio irrevocably visible.
      try? await Task.sleep(for: .milliseconds(5))
    }
  }
}

private struct PacketReader {
  let output: LiveInput.Output
  private(set) var timing: CaptureTiming
  private var pending: [Float] = []
  private var nextSampleTime: Double?

  init(sampleRate: Double, output: LiveInput.Output) {
    timing = CaptureTiming(sampleRate: sampleRate)
    self.output = output
  }

  mutating func drain(_ ring: VCInputRing, input: LiveInput) async -> VoiceComposerError? {
    let capacity = UInt32(VCInputFrameCapacity)
    var samples = [Float](repeating: 0, count: Int(capacity))

    defer { ring.close() }

    do {
      while true {
        let packet = ring.read(into: &samples, capacity: capacity)
        switch packet.status {
        case .samples:
          let count = await input.acceptedFrames(packet, rate: timing.sampleRate)
          try append(packet, samples: samples, count: count, input: input)
        case .waiting:
          try await Task.sleep(for: .milliseconds(8))
        case .finished:
          try publish()
          return timing.discontinuities == 0 ? nil : .recordingFailed
        case .overflow, .invalid:
          timing.overflowed = packet.status == .overflow
          try publish()
          return .recordingFailed
        @unknown default:
          return .recordingFailed
        }
      }
    } catch {
      return .recordingFailed
    }
  }
}

// MARK: - Batches

extension PacketReader {
  private mutating func append(
    _ packet: VCInputPacket,
    samples: [Float],
    count: Int,
    input: LiveInput
  ) throws {
    timing.trimmedFrames += Int(packet.frames) - count
    guard count > 0 else {
      return
    }

    if packet.hasSampleTime, let nextSampleTime, abs(packet.sampleTime - nextSampleTime) > 0.5 {
      if timing.discontinuities == 0 {
        input.recordFirstGap(at: Double(timing.totalFrames) / timing.sampleRate)
      }

      timing.discontinuities += 1
    }

    nextSampleTime = packet.hasSampleTime ? packet.sampleTime + Double(packet.frames) : nil

    timing.hostTime = packet.hostTime
    timing.frames = count
    timing.count += 1
    timing.totalFrames += count

    // Show the first input promptly. Batch subsequent I/O slices for the existing writer.
    pending.append(contentsOf: samples.prefix(count))
    if timing.count == 1 || Double(pending.count) >= timing.sampleRate / 10 {
      try publish()
    }
  }

  private mutating func publish() throws {
    guard !pending.isEmpty else {
      return
    }

    guard case .enqueued = output.yield(pending) else {
      throw VoiceComposerError.recordingFailed
    }

    pending.removeAll(keepingCapacity: false)
  }
}
