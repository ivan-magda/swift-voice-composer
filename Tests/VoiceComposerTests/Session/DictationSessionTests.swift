import Combine
import Foundation
import Testing

@testable import VoiceComposerDictation

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DictationSessionTests {
  private let model = DictationModel(route: .legacy(Locale(identifier: "en-US")))

  @Test func aCustomRecognizerRevisesTheTextAndDeliversTheLanguageOfThisTake() async throws {
    // given
    let detected = Locale(identifier: "uk-UA")
    let recognition = SpeechRecognition.custom { locale in
      .model(
        SpeechRecognition.Model(
          locale: locale,
          status: { .installed },
          install: { _ in Issue.record("A start must not install models") },
          transcribe: { audio, progress in
            #expect(audio.sampleRate == 24_000)
            for await _ in audio.samples {
              await progress.detected(detected)
              await progress.update("Доброго")
            }

            return "Добрий день."
          }
        )
      )
    }
    let availability = await DictationModel.availability(using: recognition)
    guard case .installed(let selected) = availability else {
      Issue.record("Expected a locally installed model")
      return
    }

    let capture = ScriptedCapture()
    let session = DictationSession(capture: capture) { try await $0.prepare() }
    session.start(using: selected)
    try await waitForListening(session)
    capture.samples?([0.5])
    try await wait(session) { $0 == .listening("Доброго") }

    // when
    session.stop()
    capture.event?(.stopped(duration: 1, complete: true, error: nil))
    try await waitForEnd(session)

    // then
    #expect(session.state == .finished("Добрий день.", reason: .stopped))
    #expect(session.detectedLocale == detected)

    // when
    session.cancel()

    // then
    #expect(session.detectedLocale == nil)
  }

  @Test func stopDrainsAcceptedAudioAndReplacesThePartialText() async throws {
    // given
    let capture = ScriptedCapture()
    let session = DictationSession(capture: capture) { _ in
      SpeechPipeline { samples, progress in
        var words = ""
        for await _ in samples {
          words += words.isEmpty ? "At" : " seven"
          await progress.update(words)
        }

        await progress.update(words + ".")
      }
    }
    session.start(using: model)
    try await waitForListening(session)
    capture.samples?([0.5])
    try await wait(session) { $0 == .listening("At") }

    // when
    session.stop()
    #expect(capture.paused)
    #expect(session.state == .finishing("At"))
    capture.samples?([0.2])
    capture.event?(.stopped(duration: 1, complete: true, error: nil))
    try await waitForEnd(session)

    // then
    #expect(session.state == .finished("At seven.", reason: .stopped))
  }

  @Test(arguments: [
    (
      VoiceComposerError.recordingInterrupted, true,
      DictationSession.State.finished("The station.", reason: .interrupted)
    ),
    (.recordingLimitReached, true, .finished("The station.", reason: .durationLimit)),
    (.recordingFailed, false, .failed(.recordingFailed, partialText: "The station.")),
  ])
  func automaticStopDrainsTheLastWordsButOnlySucceedsForIntactAudio(
    error: VoiceComposerError,
    complete: Bool,
    expected: DictationSession.State
  ) async throws {
    // given
    let capture = ScriptedCapture()
    let session = DictationSession(capture: capture) { _ in
      SpeechPipeline { samples, progress in
        for await _ in samples {
          await progress.update("The")
        }

        await progress.update("The station.")
      }
    }
    session.start(using: model)
    try await waitForListening(session)
    capture.samples?([0.5])
    try await wait(session) { $0 == .listening("The") }

    // when
    capture.event?(.stopped(duration: 1, complete: complete, error: error))
    try await waitForEnd(session)

    // then
    #expect(session.state == expected)
  }

  @Test func cancelledCaptureCannotStopItsReplacement() async throws {
    // given
    let capture = ScriptedCapture()
    let session = DictationSession(capture: capture) { _ in
      SpeechPipeline { samples, _ in
        for await _ in samples {}
      }
    }
    session.start(using: model)
    try await waitForListening(session)
    let staleEvent = try #require(capture.event)

    // when
    session.cancel()
    #expect(session.state == .idle)
    session.start(using: model)
    try await waitForListening(session)
    staleEvent(.stopped(duration: 1, complete: false, error: .recordingFailed))

    // then
    #expect(session.state == .listening(""))
    session.cancel()
  }

  @Test func subscriberCanCancelDuringStartup() {
    // given
    let session = DictationSession(capture: ScriptedCapture()) { _ in
      throw DictationError.recognitionUnavailable
    }
    let observation = session.$state.sink { state in
      if state == .preparing {
        session.cancel()
      }
    }
    defer { observation.cancel() }

    // when
    session.start(using: model)

    // then
    #expect(session.state == .idle)
  }

  @Test func recognizerFailureReleasesTheMicrophoneAndKeepsPartialText() async throws {
    // given
    let capture = ScriptedCapture()
    let session = DictationSession(capture: capture) { _ in
      SpeechPipeline { samples, progress in
        for await _ in samples {
          await progress.update("A train")
          throw DictationError.recognitionAccessDenied
        }
      }
    }
    session.start(using: model)
    try await waitForListening(session)

    // when
    capture.samples?([0.5])
    try await waitForEnd(session)

    // then
    #expect(capture.discarded)
    #expect(session.state == .failed(.recognitionAccessDenied, partialText: "A train"))
  }

  @Test func recognizerCanFailWhileTheMicrophoneIsStillStarting() async throws {
    // given
    let capture = ScriptedCapture()
    let (requests, requested) = AsyncStream.makeStream(of: Void.self)
    let (grants, grant) = AsyncStream.makeStream(of: Void.self)
    defer { grant.finish() }
    capture.onStart = {
      requested.yield()
      _ = await grants.first { @Sendable _ in true }
    }
    let session = DictationSession(capture: capture) { _ in
      SpeechPipeline { _, _ in
        _ = await requests.first { @Sendable _ in true }
        throw DictationError.modelNotInstalled
      }
    }

    // when
    session.start(using: model)
    try await waitForEnd(session)

    // then
    #expect(capture.discarded)
    #expect(session.state == .failed(.modelNotInstalled, partialText: ""))
  }
}

// MARK: - Observation

extension DictationSessionTests {
  private func waitForListening(_ session: DictationSession) async throws {
    try await wait(session) { $0 == .listening("") }
  }

  private func waitForEnd(_ session: DictationSession) async throws {
    try await wait(session) { state in
      switch state {
      case .failed, .finished:
        true
      default:
        false
      }
    }
  }

  private func wait(
    _ session: DictationSession,
    until ready: (DictationSession.State) -> Bool
  ) async throws {
    let (states, updates) = AsyncStream.makeStream(of: DictationSession.State.self)
    let observation = session.$state.sink { updates.yield($0) }
    defer { observation.cancel() }

    for await state in states where ready(state) {
      return
    }

    throw CancellationError()
  }
}

// MARK: - Scripted microphone

/// Holds startup open on demand and lets tests deliver the last samples after pause.
@MainActor
private final class ScriptedCapture: DictationCapture {
  var onStart: (() async -> Void)?
  var samples: (@Sendable ([Float]) -> Void)?
  var event: (@MainActor (AudioEvent) -> Void)?
  var paused = false
  var discarded = false

  func reserveInput(onInterruption: (@MainActor @Sendable () -> Void)?) throws {}

  func start(
    maximumDuration: TimeInterval,
    management: AudioSessionManagement,
    onSamples: @escaping @Sendable ([Float]) -> Void,
    onEvent: @escaping @MainActor (AudioEvent) -> Void
  ) async throws {
    discarded = false
    paused = false
    samples = onSamples
    event = onEvent
    await onStart?()
  }

  func pause() {
    paused = true
  }

  func discard() {
    discarded = true
  }
}
