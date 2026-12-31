import AVFAudio
import Foundation
import Testing

@testable import VoiceComposerDictation

@MainActor
@Suite(.serialized)
struct AudioCaptureTests {
  @Test
  func pauseDrainsAcceptedFramesAndRejectsLateCallbacks() async throws {
    // given
    let input = MicrophoneInput()
    let (counts, saved) = AsyncStream.makeStream(of: Int.self)
    let capture = AudioCapture(
      input: input,
      sampleRate: 48_000,
      remainingFrames: 48_000,
      draft: CaptureDraft(frames: 24_000, workspace: nil, append: { _ in }),
      onSamples: { saved.yield($0.count) }
    )

    let buffer = try packet()
    input.receive(buffer, sampleRate: 48_000)
    let first = try await input.firstChunk()
    input.receive(buffer, sampleRate: 48_000)

    // when
    input.finish(throwing: .recordingInterrupted)
    input.receive(buffer, sampleRate: 48_000)

    var duration: TimeInterval?
    let result = await capture.record(first: first) { event in
      switch event {
      case .progress(let time, _):
        duration = time
      case .stopped:
        Issue.record("Only the draft can finish a recording")
      }
    }

    saved.finish()
    var speechFrames = 0
    for await count in counts {
      speechFrames += count
    }

    // then
    #expect(result.complete)
    #expect(result.error == .recordingInterrupted)
    #expect(result.segment?.frames == 4800)
    #expect(speechFrames == 4800)
    #expect(duration == 1.2)
  }

  @Test(arguments: [
    (3000, 3000, VoiceComposerError.recordingLimitReached),
    (6000, 4800, nil),
  ])
  func dictationDeliversNormalizedSpeechWithoutFilesOrLevels(
    frameLimit: Int,
    expectedFrames: Int,
    expectedError: VoiceComposerError?
  ) async throws {
    // given
    let input = MicrophoneInput()
    let (samples, output) = AsyncStream.makeStream(of: [Float].self)
    let capture = AudioCapture(
      input: input,
      sampleRate: 48_000,
      remainingFrames: frameLimit,
      draft: nil,
      onSamples: { output.yield($0) }
    )

    let buffer = try packet()
    input.receive(buffer, sampleRate: 48_000)
    let first = try await input.firstChunk()
    let channel = try #require(buffer.floatChannelData?.pointee)
    channel.update(repeating: -0.3, count: 4800)
    input.receive(buffer, sampleRate: 48_000)
    input.finish()

    // when
    let result = await capture.record(first: first) { _ in
      Issue.record("Dictation does not need waveform levels")
    }

    output.finish()
    var speech: [Float] = []
    for await chunk in samples {
      speech.append(contentsOf: chunk)
    }

    // then
    #expect(result.complete)
    #expect(result.segment == nil)
    #expect(result.error == expectedError)
    #expect(result.frames == expectedFrames)
    try #require(speech.count == expectedFrames)
    #expect(speech[1200] > 0.25)
    #expect(speech[2700] < -0.25)
  }

  @Test
  func captureLimitUsesRemainingFramesOfTheWholeDraft() async throws {
    // given
    let input = MicrophoneInput()
    let capture = AudioCapture(
      input: input,
      sampleRate: 48_000,
      remainingFrames: 3000,
      draft: CaptureDraft(frames: 21_000, workspace: nil, append: { _ in }),
      onSamples: { _ in }
    )

    let buffer = try packet()
    input.receive(buffer, sampleRate: 48_000)
    let first = try await input.firstChunk()
    input.receive(buffer, sampleRate: 48_000)
    input.finish()

    // when
    let result = await capture.record(first: first) { _ in }

    // then
    #expect(result.complete)
    #expect(result.error == .recordingLimitReached)
    #expect(result.segment?.frames == 3000)
  }

  /// One level per live packet would turn quick syllables into a flat line.
  @Test
  func aPacketReportsTheLoudnessOfItsParts() async throws {
    // given
    let input = MicrophoneInput()
    let capture = AudioCapture(
      input: input,
      sampleRate: 48_000,
      remainingFrames: 48_000,
      draft: CaptureDraft(frames: 0, workspace: nil, append: { _ in }),
      onSamples: { _ in }
    )

    let syllable = try packet()
    let channel = try #require(syllable.floatChannelData?.pointee)
    channel.update(repeating: 0, count: 1600)
    channel.advanced(by: 3200).update(repeating: 0, count: 1600)
    input.receive(syllable, sampleRate: 48_000)
    let first = try await input.firstChunk()
    input.finish()

    // when
    var levels: [Float] = []
    var duration: TimeInterval = 0
    _ = await capture.record(first: first) { event in
      if case .progress(let time, let level) = event {
        duration = time
        levels.append(level)
        // A busy main actor receives the rest of the packet later.
        usleep(20_000)
      }
    }

    // then
    try #require(levels.count >= 3)
    #expect(levels[0] < 0.1)
    #expect(levels[1] > 0.7)
    #expect(try #require(levels.last) < 0.1)
    #expect(duration == 0.1)
  }

  @Test(arguments: [true, false])
  func mixesAllChannelsBeforeTheTapBufferIsReused(interleaved: Bool) async throws {
    // given
    let input = MicrophoneInput()
    let format = try #require(
      AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 24_000,
        channels: 2,
        interleaved: interleaved
      )
    )
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 3))
    buffer.frameLength = 3

    let data = try #require(buffer.floatChannelData)
    if interleaved {
      data[0].update(from: [0.25, 0.75, -0.75, -0.25, 1, -1], count: 6)
    } else {
      data[0].update(from: [0.25, -0.75, 1], count: 3)
      data[1].update(from: [0.75, -0.25, -1], count: 3)
    }

    // when
    input.receive(buffer, sampleRate: 24_000)
    data[0].update(repeating: 0, count: 3)
    let samples = try await input.firstChunk()

    // then
    #expect(samples == [0.5, -0.5, 0])
  }

  @Test(.timeLimit(.minutes(1)))
  func cancelingManualAccessReleasesTheInputBeforeTheHostResponds() async throws {
    // given
    let first = DraftAudio()
    let other = MicrophoneCapture()
    let (requests, requested) = AsyncStream<AudioOperation>.makeStream()
    let (responses, respond) = AsyncStream<Bool>.makeStream()
    let delayed = AudioSessionManagement.manual { operation in
      requested.yield(operation)
      _ = await responses.first { @Sendable _ in true }
      return nil
    }

    try first.reserveInput()
    #expect(throws: VoiceComposerError.microphoneBusy) {
      try other.reserveInput()
    }

    let pending = Task {
      try await first.start(maximumDuration: 1, management: delayed) { _ in
        Issue.record("Canceled setup must not deliver audio")
      }
    }

    let operation = await requests.first { @Sendable _ in true }
    try #require(operation == .record)

    let denied = AudioSessionManagement.manual { _ in nil }
    await #expect(throws: VoiceComposerError.microphoneBusy) {
      try await other.start(maximumDuration: 1, management: denied) { _ in }
    }

    // when
    first.pause()
    await #expect(throws: VoiceComposerError.audioAccessDenied) {
      try await other.start(maximumDuration: 1, management: denied) { _ in }
    }

    // then
    await #expect(throws: CancellationError.self) {
      try await pending.value
    }

    respond.yield(false)
  }
}

// MARK: - Captured audio

extension AudioCaptureTests {
  private func packet() throws -> AVAudioPCMBuffer {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
    buffer.frameLength = 4800

    let channel = try #require(buffer.floatChannelData?.pointee)
    channel.update(repeating: 0.3, count: 4800)
    return buffer
  }
}
