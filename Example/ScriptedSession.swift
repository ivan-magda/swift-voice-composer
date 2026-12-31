#if DEBUG
  import AVFAudio
  import Foundation

  @testable import VoiceComposer
  @testable import VoiceComposerDictation

  @MainActor
  func makeDemoSession() -> VoiceComposerSession {
    VoiceComposerSession(media: ScriptedMedia(), defaults: .standard)
  }

  @MainActor
  func startDemoRecording(_ session: VoiceComposerSession) {
    guard session.media is ScriptedMedia, session.phase == .idle else {
      return
    }

    session.send(.action(.capture(.start)))
  }

  @MainActor
  func pendingDemoDownload(_ session: VoiceComposerSession) -> (() -> Void)? {
    (session.media as? ScriptedMedia)?.finishHeldDownload
  }

  // MARK: - Prerecorded phrases

  /// Station.m4a contains three synthetic Samantha utterances at 24 kHz, losslessly encoded.
  /// Each start adds one whole phrase, even on an early pause. The last word arrives late.
  private struct Phrase: Sendable {
    let text: String
    let frames: Range<Int>
    let wordTicks: [Int]

    static let script = [
      Phrase(
        text: "Let’s meet, let’s meet at seven by the station.",
        frames: 0..<72_000,
        wordTicks: [6, 12, 21, 26, 30, 36, 39, 43]
      ),
      Phrase(
        text: "I’ll bring coffee.",
        frames: 72_000..<100_800,
        wordTicks: [5, 10]
      ),
      Phrase(
        text: "See you there.",
        frames: 100_800..<124_800,
        wordTicks: [4, 8]
      ),
    ]

    // Show a new level every 50 ms. Bound silent padding to 15 seconds per phrase.
    static let framesPerTick = 1_200
    static let tickLimit = 300

    @concurrent
    func read() async throws -> [Float] {
      guard let url = Bundle.main.url(forResource: "Station", withExtension: "m4a") else {
        throw VoiceComposerError.recordingFailed
      }

      let file = try AVAudioFile(forReading: url)
      file.framePosition = AVAudioFramePosition(frames.lowerBound)

      guard
        let buffer = AVAudioPCMBuffer(
          pcmFormat: file.processingFormat,
          frameCapacity: AVAudioFrameCount(frames.count)
        )
      else {
        throw VoiceComposerError.recordingFailed
      }

      try file.read(into: buffer)

      guard let channel = buffer.floatChannelData?.pointee, buffer.frameLength == frames.count
      else {
        throw VoiceComposerError.recordingFailed
      }

      return Array(UnsafeBufferPointer(start: channel, count: frames.count))
    }
  }

  private struct Take: Sendable {
    let id: UUID
    let phrase: Phrase
    let samples: [Float]
    let transcribes: Bool
    var tick = 0

    var duration: TimeInterval {
      Double(tick * Phrase.framesPerTick) / AudioSegment.sampleRate
    }

    var level: Float {
      let end = tick * Phrase.framesPerTick
      guard end <= samples.count else {
        return 0
      }

      // The live microphone reports the same decibel scale.
      let frames = samples[(end - Phrase.framesPerTick)..<end]
      let power = frames.reduce(Float.zero) { $0 + $1 * $1 } / Float(frames.count)
      return min(max((10 * log10(max(power, 0.000_001)) + 60) / 60, 0), 1)
    }

    @concurrent
    func save(in workspace: AudioWorkspace?) async throws -> AudioSegment {
      let frames = max(samples.count, tick * Phrase.framesPerTick)
      let writer = try PCMWriter(
        workspace: workspace ?? AudioWorkspace(),
        sampleRate: AudioSegment.sampleRate,
        maximumFrames: frames
      )

      _ = try writer.append(samples)
      if frames > samples.count {
        _ = try writer.append(Array(repeating: 0, count: frames - samples.count))
      }

      guard let segment = try writer.close() else {
        throw VoiceComposerError.recordingFailed
      }

      return segment
    }
  }

  // MARK: - Scripted input

  @MainActor
  private final class ScriptedMedia: ComposerMedia {
    var emit: ((ComposerEvent) -> Void)?

    private var segments: [AudioSegment] = []
    private var audio = DraftAudio()
    private var active: Take?
    private var capture: Task<Void, Never>?
    private var playback: Task<Void, Never>?

    private static let manualModel =
      CommandLine.arguments.contains("-manual-model")
      && !CommandLine.arguments.contains("-alternate")

    private var hasModel = !manualModel && !CommandLine.arguments.contains("-slow-model")
    private(set) var finishHeldDownload: (() -> Void)?
    private var download: Task<Void, Never>?

    private var duration: TimeInterval {
      segments.reduce(0) { $0 + $1.duration }
    }

    isolated deinit {
      discard()
    }

    func start(id: UUID, configuration: VoiceComposerConfiguration) {
      guard segments.count < Phrase.script.count else {
        emit?(.action(.capture(.startFailed(attempt: id, error: .recordingLimitReached))))
        return
      }

      let phrase = Phrase.script[segments.count]
      let transcribes = configuration.submissionMode != .audioOnly

      capture = Task { [weak self] in
        do {
          let samples = try await phrase.read()
          try Task.checkCancellation()
          self?.begin(Take(id: id, phrase: phrase, samples: samples, transcribes: transcribes))

          // The UI test controls both pause and completion, even on a slow runner.
          if self?.finishHeldDownload != nil {
            self?.advance(to: samples.count / Phrase.framesPerTick)
            return
          }

          let start = ContinuousClock.now
          for tick in 1...Phrase.tickLimit {
            try await Task.sleep(until: start + .milliseconds(tick * 50), clock: .continuous)
            self?.advance(to: tick)
          }

          self?.pause()
        } catch {
          if !Task.isCancelled {
            self?.emit?(.action(.capture(.startFailed(attempt: id, error: .recordingFailed))))
          }
        }
      }
    }

    func pause() {
      capture?.cancel()
      guard let take = active else {
        return
      }

      active = nil
      emit?(.action(.capture(.stopped(attempt: take.id))))

      if finishHeldDownload != nil {
        emit?(.recognized(attempt: take.id, update: .downloadingModel(percent: 40)))
      }

      let workspace = segments.first?.file.workspace

      capture = Task { [weak self, download] in
        let segment = try? await take.save(in: workspace)
        guard !Task.isCancelled else {
          return
        }

        self?.finishAudio(take, segment: segment)

        if take.transcribes {
          await download?.value
          try? await Task.sleep(for: .milliseconds(1_300))
          guard !Task.isCancelled else {
            return
          }

          self?.emit?(.recognized(attempt: take.id, update: .final(take.phrase.text)))
        }
      }
    }

    func discard() {
      capture?.cancel()
      download?.cancel()
      finishHeldDownload = nil
      active = nil
      stopPlayback()
      audio.discard()
      segments.removeAll()
    }

    func interruptCapture() {}

    func revokeAccess() {
      audio.revokeAccess()
    }

    func supportsEnhancement(_ configuration: VoiceComposerConfiguration) -> Bool {
      if case .disabled = configuration.textEnhancement {
        return false
      }

      return true
    }

    func improve(_ text: String, configuration: VoiceComposerConfiguration) async throws -> String {
      try await Task.sleep(for: .milliseconds(830))
      return text.replacingOccurrences(of: "Let’s meet, let’s meet", with: "Let’s meet")
    }
  }

  // MARK: - Timing and waveform

  extension ScriptedMedia {
    private func begin(_ take: Take) {
      active = take

      let model: RecognitionState = hasModel ? .listening : .preparing
      let recognition = take.transcribes ? model : .disabled
      emit?(.action(.capture(.started(attempt: take.id, recognition: recognition))))

      if take.transcribes && !hasModel {
        downloadModel(for: take.id)
      }
    }

    private func downloadModel(for id: UUID) {
      emit?(.recognized(attempt: id, update: .downloadingModel(percent: 0)))

      if Self.manualModel {
        let (steps, completion) = AsyncStream<Void>.makeStream()
        finishHeldDownload = { completion.finish() }
        download = Task { [weak self] in
          var iterator = steps.makeAsyncIterator()
          _ = await iterator.next()

          if !Task.isCancelled {
            self?.finishDownload(for: id)
          }
        }
        return
      }

      download = Task { [weak self] in
        do {
          try await Task.sleep(for: .seconds(1.5))

          for percent in stride(from: 4, through: 100, by: 4) {
            self?.emit?(.recognized(attempt: id, update: .downloadingModel(percent: percent)))
            try await Task.sleep(for: .milliseconds(300))
          }

          try await Task.sleep(for: .milliseconds(500))
          self?.finishDownload(for: id)
        } catch {
          // Deleting the draft stops the script.
        }
      }
    }

    private func finishDownload(for id: UUID) {
      finishHeldDownload = nil
      hasModel = true
      emit?(.recognized(attempt: id, update: .ready))

      if let take = active {
        publishWords(of: take)
      }
    }

    private func advance(to tick: Int) {
      active?.tick = tick
      guard let take = active else {
        return
      }

      let progress = CaptureEvent.progress(
        attempt: take.id,
        duration: duration + take.duration,
        level: take.level
      )
      emit?(.action(.capture(progress)))

      if take.transcribes && hasModel && take.phrase.wordTicks.contains(tick) {
        publishWords(of: take)
      }
    }

    private func publishWords(of take: Take) {
      let heard = take.phrase.wordTicks.count { $0 <= take.tick }
      let words = take.phrase.text.split(separator: " ").prefix(heard)
      emit?(.recognized(attempt: take.id, update: .partial(words.joined(separator: " "))))
    }

    private func finishAudio(_ take: Take, segment: AudioSegment?) {
      let id = take.id
      guard let segment else {
        emit?(
          .audioReady(attempt: id, duration: duration, complete: false, error: .recordingFailed)
        )
        return
      }

      segments.append(segment)
      audio = DraftAudio(segments: segments)
      let end = segments.count == Phrase.script.count || take.tick == Phrase.tickLimit
      emit?(
        .audioReady(
          attempt: id,
          duration: duration,
          complete: true,
          error: end ? .recordingLimitReached : nil
        )
      )
    }
  }

  // MARK: - Real playback and export

  extension ScriptedMedia {
    func play(id: UUID, from position: TimeInterval, management: AudioSessionManagement) {
      playback = Task { [weak self, audio, emit] in
        guard !Task.isCancelled else {
          return
        }

        do {
          try await audio.play(
            from: position,
            management: management,
            onProgress: { emit?(.action(.player(.playbackProgress(id: id, position: $0)))) },
            onEnd: { emit?(.action(.player(.playbackEnded(id: id, end: $0)))) }
          )
          self?.emit?(.action(.player(.playbackStarted(id: id))))
        } catch {
          self?.emit?(.action(.player(.playbackEnded(id: id, end: PlaybackEnd(error)))))
        }
      }
    }

    func stopPlayback() {
      playback?.cancel()
      audio.stopPlayback()
    }

    func export() async throws -> any RecordingLease {
      try await audio.export()
    }
  }
#endif
