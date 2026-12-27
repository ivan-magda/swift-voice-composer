import Foundation
import Testing

@testable import VoiceComposer

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RecognitionAttemptTests {
  @Test(arguments: [SubmissionMode.textOnly, .textAndAudio()])
  func aShortTakeKeepsItsWordsWhileTheModelDownloads(mode: SubmissionMode) async throws {
    // given
    let (downloads, model) = AsyncStream.makeStream(of: Void.self)
    let speech = SpeechPipeline { samples, progress in
      await progress.downloadingModel()
      _ = await downloads.first { @Sendable _ in true }
      await progress.ready()

      for try await _ in samples {
        await progress.update("At seven")
      }
    }

    let timeLimit = ScriptedTimeLimit()
    let take = try Take(mode: mode, speech: speech, timeLimit: timeLimit)
    speech.append([0.5])
    await take.wait { $0.voice?.awaitsModel == true }

    // when
    take.stop()
    await timeLimit.elapse()

    // then
    #expect(take.state.status == .loading)
    #expect(take.state.offersPlayback)
    #expect(take.state.canSubmit(.audio) == (mode != .textOnly))

    // when
    model.yield()
    await take.wait { $0.voice?.recognition.isPending == false }

    // then
    #expect(take.state.notice == nil)
    #expect(take.state.voice?.transcript == "At seven")
    #expect(take.state.canSubmit(.text))
  }

  @Test(arguments: [true, false])
  func aRecognizerThatHangsStillTimesOut(afterDownload: Bool) async throws {
    // given
    let (downloads, model) = AsyncStream.makeStream(of: Void.self)
    let speech = SpeechPipeline { _, progress in
      if afterDownload {
        await progress.downloadingModel()
        _ = await downloads.first { @Sendable _ in true }
        await progress.ready()
      }

      try await Task.sleep(for: .seconds(3_600))
    }

    let timeLimit = ScriptedTimeLimit()
    let take = try Take(mode: .textAndAudio(), speech: speech, timeLimit: timeLimit)
    await take.wait { $0.voice?.awaitsModel == afterDownload }

    // when
    take.stop()
    model.yield()
    await take.wait { $0.voice?.awaitsModel == false }
    await timeLimit.elapse()
    await take.wait { $0.voice?.recognition.isPending == false }

    // then
    #expect(take.state.notice == .failure(.recognitionTimedOut))
    #expect(take.state.canSubmit(.audio))
  }

  /// Minutes of sound can wait for the model, and their words take longer than one limit.
  @Test func newWordsRenewTheTimeLimit() async throws {
    // given
    let (words, recognizer) = AsyncStream.makeStream(of: String.self)
    let speech = SpeechPipeline { _, progress in
      await progress.ready()
      for await text in words {
        await progress.update(text)
      }
    }

    let timeLimit = ScriptedTimeLimit()
    let take = try Take(mode: .textAndAudio(), speech: speech, timeLimit: timeLimit)
    await take.wait { $0.voice?.recognition == .listening }
    take.stop()
    let first = await timeLimit.current()

    // when
    recognizer.yield("At seven")
    await take.wait { $0.voice?.fragment == "At seven" }
    await timeLimit.elapse(first)

    // then
    #expect(take.state.voice?.recognition == .finalizing)

    // when
    await timeLimit.elapse()

    // then
    #expect(take.state.notice == .failure(.recognitionTimedOut))
    #expect(take.state.voice?.transcript == "At seven")
  }
}

// MARK: - Scripted take

/// Time passes only when the test says so.
@MainActor
private final class ScriptedTimeLimit {
  private var running: AsyncStream<Void>.Continuation?

  func wait() async {
    let (elapsed, signal) = AsyncStream.makeStream(of: Void.self)
    running = signal
    _ = await elapsed.first { @Sendable _ in true }
  }

  /// Expires the limit that is already running. One that starts later is unaffected.
  func elapse() async {
    await elapse(current())
  }

  func elapse(_ limit: AsyncStream<Void>.Continuation?) async {
    limit?.yield()
    await letTasksRun()
  }

  func current() async -> AsyncStream<Void>.Continuation? {
    await letTasksRun()
    return running
  }

  private func letTasksRun() async {
    await Task {}.value
  }
}

@MainActor
private final class Take {
  private(set) var state: ComposerState
  private let id: UUID
  private let updates = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
  private var attempt: RecognitionAttempt?

  init(mode: SubmissionMode, speech: SpeechPipeline, timeLimit: ScriptedTimeLimit) throws {
    state = ComposerState(mode: mode)
    state.send(.action(.capture(.start)))
    id = try #require(state.pendingStart)
    state.send(.action(.capture(.started(attempt: id, recognition: .preparing))))

    attempt = RecognitionAttempt(
      speech: speech,
      timeLimit: { await timeLimit.wait() },
      onUpdate: { [weak self] in self?.receive($0) }
    )
  }

  func stop() {
    attempt?.finish()
    state.stop(attempt: id)
    state.readyAudio(attempt: id)
  }

  func wait(until condition: (ComposerState) -> Bool) async {
    guard !condition(state) else {
      return
    }

    for await _ in updates.stream where condition(state) {
      return
    }
  }

  private func receive(_ update: RecognitionUpdate) {
    state.send(.recognized(attempt: id, update: update))
    state.send(.transcriptVisible(attempt: id))
    updates.continuation.yield()
  }
}
