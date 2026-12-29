import AVFAudio
import Foundation

/// Serializes activation and teardown for a single recording or playback attempt.
actor AudioHardware {
  private let engine = AVAudioEngine()
  private var observer: NSObjectProtocol?

  private var player: AVAudioPlayerNode?
  private var hasTap = false
  private var sink: InputSink?
  private var closed = false
  private var playing: [AudioSegment] = []

  #if !os(macOS)
    private var activated = false
  #endif

  func prepare(
    for operation: AudioOperation,
    management: AudioSessionManagement,
    onChange: @escaping @Sendable () -> Void
  ) throws {
    try checkOpen()

    #if !os(macOS)
      if case .automatic = management {
        do {
          try activate(for: operation)
        } catch {
          throw VoiceComposerError.audioAccessDenied
        }
      }
    #endif

    observer = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange,
      object: engine,
      queue: nil
    ) { _ in
      onChange()
    }
  }

  func record(into input: MicrophoneInput) throws -> Double {
    try checkOpen()

    if engine.isInManualRenderingMode {
      let rate = try input.install(on: engine.inputNode)
      hasTap = true
      try engine.start()
      return rate
    }

    let sink = try InputSink(engine: engine)
    self.sink = sink
    try input.start(sink.ring, rate: sink.rate)
    try engine.start()
    return sink.rate
  }

  func play(
    _ segments: [AudioSegment],
    from start: TimeInterval,
    onEnd: @escaping @Sendable () -> Void
  ) throws {
    try checkOpen()

    let output = engine.outputNode.outputFormat(forBus: 0)
    guard output.sampleRate > 0, output.channelCount > 0,
      let format = AVAudioFormat(standardFormatWithSampleRate: AudioSegment.sampleRate, channels: 1)
    else {
      throw VoiceComposerError.playbackFailed
    }

    let node = AVAudioPlayerNode()
    player = node
    playing = segments

    engine.attach(node)
    try connect(node, format: format)
    try schedule(segments, on: node, from: start, onEnd: onEnd)

    try engine.start()

    #if compiler(>=6.4)
      if #available(iOS 27, macOS 27, macCatalyst 27, *) {
        try node.playAudio()
        return
      }
    #endif
    node.play()
  }

  func elapsed() -> TimeInterval? {
    guard let player, let time = player.lastRenderTime,
      let position = player.playerTime(forNodeTime: time), position.sampleRate > 0
    else {
      return nil
    }

    return max(0, Double(position.sampleTime) / position.sampleRate)
  }

  func stop() {
    closed = true
    if let observer {
      NotificationCenter.default.removeObserver(observer)
    }

    player?.stop()
    engine.stop()

    if let sink {
      sink.close(afterStopping: engine)
      self.sink = nil
    }

    if hasTap {
      engine.inputNode.removeTap(onBus: 0)
    }

    playing.removeAll()

    #if !os(macOS)
      if activated {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
      }
    #endif
  }
}

// MARK: - Device setup

extension AudioHardware {
  #if !os(macOS)
    private func activate(for operation: AudioOperation) throws {
      let session = AVAudioSession.sharedInstance()
      switch operation {
      case .record:
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
      case .play:
        try session.setCategory(.playback, mode: .default)
      }

      try session.setActive(true)
      activated = true
    }
  #endif

  private func checkOpen() throws {
    try Task.checkCancellation()
    guard !closed else {
      throw CancellationError()
    }
  }

  private func connect(_ player: AVAudioPlayerNode, format: AVAudioFormat) throws {
    #if compiler(>=6.4)
      if #available(iOS 27, macOS 27, macCatalyst 27, *) {
        try engine.connectNode(player, to: engine.mainMixerNode, format: format)
        return
      }
    #endif
    engine.connect(player, to: engine.mainMixerNode, format: format)
  }

  private func schedule(
    _ segments: [AudioSegment],
    on node: AVAudioPlayerNode,
    from start: TimeInterval,
    onEnd: @escaping @Sendable () -> Void
  ) throws {
    var skip = Int(start * AudioSegment.sampleRate)
    for (index, segment) in segments.enumerated() {
      if skip >= segment.frames {
        skip -= segment.frames
        continue
      }

      let file = try segment.open()
      let last = index == segments.count - 1
      let count = segment.frames - skip
      guard let frames = AVAudioFrameCount(exactly: count) else {
        throw VoiceComposerError.playbackFailed
      }

      node.scheduleSegment(
        file,
        startingFrame: AVAudioFramePosition(skip),
        frameCount: frames,
        at: nil,
        completionCallbackType: .dataPlayedBack
      ) { @Sendable _ in
        if last {
          onEnd()
        }
      }

      skip = 0
    }
  }
}
