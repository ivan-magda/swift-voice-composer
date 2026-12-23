import Foundation
import Testing

@testable import VoiceComposer

struct ComposerStateTests {
  @Test func finalWordsRequireFreshConfirmation() throws {
    // given
    var state = ComposerState()
    let segment = try state.record()
    state.send(.recognized(segment, .partial("Meet at se")))
    state.send(.recognized(segment, .partial("Meet at seven")))

    // when
    #expect(state.confirm(.text).isEmpty)
    state.stop(segment)
    state.readyAudio(segment)
    #expect(state.offersPlayback)
    #expect(!state.canResume)
    #expect(state.confirm(.text).isEmpty)
    #expect(state.confirm(.audio).isEmpty)
    #expect(state.transition(.action(.editor(.openEditor(2)))).isEmpty)
    #expect(state.transition(.action(.editor(.enhance))).isEmpty)
    let effects = state.transition(.recognized(segment, .final("Meet at seven by the station.")))

    // then
    #expect(effects.isEmpty)
    state.send(.transcriptVisible(segment))
    #expect(state.phase == .reviewing)
    #expect(state.canResume)
    #expect(state.confirm(.text).submittedTexts == ["Meet at seven by the station."])
  }

  @Test func finalTextDoesNotWaitForAudio() throws {
    // given
    var state = ComposerState()
    let id = try state.record()
    state.stop(id)

    // when
    state.send(.recognized(id, .final("Full\nmessage")))
    state.send(.transcriptVisible(id))

    // then
    #expect(!state.offersPlayback)
    #expect(!state.canResume)
    #expect(state.confirm(.text).submittedTexts == ["Full\nmessage"])
  }

  @Test func firstDirectActionWinsEvenIfReceiverFails() throws {
    // given
    var state = ComposerState(mode: .textAndAudio(.directActions))
    let segment = try state.record()
    state.stop(segment)
    state.readyAudio(segment)

    // when
    #expect(state.confirm(.audio).count == 1)
    let attempt = try #require(state.submission)
    state.send(.recognized(segment, .final("Available on retry")))
    state.send(.transcriptVisible(segment))
    #expect(state.confirm(.text).isEmpty)
    state.send(.action(.discard))
    #expect(state.phase == .submitting)
    state.send(.submitted(attempt, .rejected))

    // then
    #expect(state.phase == .reviewing)
    #expect(state.offersPlayback)
    #expect(state.notice == .rejected)
    #expect(state.confirm(.text).submittedTexts == ["Available on retry"])
    state.send(.submitted(attempt, .accepted))
    #expect(state.phase == .submitting)
  }

  @Test func timeoutPersistsAcrossSuccessfulAppend() throws {
    // given
    var state = ComposerState()
    let first = try state.record()
    state.send(.recognized(first, .partial("Seven")))
    state.stop(first)
    state.readyAudio(first)
    state.send(.recognized(first, .timedOut))

    // when
    let second = try state.record()
    state.send(.recognized(first, .final("Wrong")))
    state.send(.recognized(second, .partial("by")))
    state.stop(second)
    state.readyAudio(second)
    state.send(.recognized(second, .final("by the station.")))

    // then
    #expect(state.voice?.transcript == "Seven by the station.")
    #expect(state.voice?.recognition == .incomplete)
    #expect(state.confirm(.text).isEmpty)
    #expect(!state.canEnhance)
    state.send(.action(.editor(.openEditor(0))))
    #expect(state.confirm(.text).submittedTexts == ["Seven by the station."])
  }

  @Test func aSecondSeekCountsWhilePlaybackRestarts() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.player(.togglePlayback)))

    // when
    state.send(.action(.player(.seek(0.5))))
    state.send(.action(.player(.seek(1))))

    // then
    #expect(state.position == 1)
    #expect(state.isPlaying)

    // when
    state.send(.action(.player(.togglePlayback)))

    // then
    #expect(!state.isPlaying)
    #expect(state.position == 1)
  }

  @Test func resumeKeepsChoiceAndStopsPlayback() throws {
    // given
    var state = ComposerState()
    let first = try state.review()
    state.send(.action(.select(.audio)))
    state.send(.action(.player(.togglePlayback)))
    guard case .starting(let player) = state.playback else {
      Issue.record("Expected the player to start")
      return
    }

    state.send(.action(.player(.playbackStarted(player))))

    // when
    let second = try state.record()
    #expect(state.playback == .stopped)
    #expect(state.confirm(.audio).isEmpty)
    state.send(.action(.player(.playbackProgress(player, 1))))
    state.send(.recognized(first, .partial("Stale")))
    state.stop(second)
    state.readyAudio(second)
    state.send(.recognized(second, .final("By the station.")))

    // then
    #expect(state.position == 0)
    #expect(state.voice?.transcript == "At seven. By the station.")
    #expect(state.selection == .audio)
    #expect(state.canSubmit(.audio))
    #expect(!state.canSubmit(.text))
  }

  @Test func cancelBeforePermissionPreservesPreviousRecording() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.capture(.start)))
    let request = try #require(state.pendingStart)

    // when
    state.send(.action(.detach))
    state.send(.action(.capture(.started(request, recognition: .preparing))))

    // then
    #expect(state.phase == .reviewing)
    #expect(state.offersPlayback)
    #expect(state.voice?.transcript == "At seven.")
  }

  @Test func aShortPreparationKeepsThePreviousOffer() throws {
    // given
    var state = ComposerState()
    let finished = try state.review()

    // when
    state.send(.action(.capture(.start)))
    state.send(.action(.capture(.delayed(finished))))

    // then
    #expect(state.captureOffer == .resume)
    #expect(state.status == nil)

    // when
    let request = try #require(state.pendingStart)
    state.send(.action(.capture(.delayed(request))))

    // then
    #expect(state.captureOffer == .cancel)
    #expect(state.status == .preparing)
  }

  @Test(arguments: [SubmissionMode.textOnly, .audioOnly])
  func reconfigurationCannotExpandAnExistingDraft(mode: SubmissionMode) throws {
    // given
    var state = ComposerState(mode: mode)
    _ = try state.review()

    // when
    state.send(.configure(VoiceComposerConfiguration()))

    // then
    #expect(state.canSubmit(.audio) == (mode == .audioOnly))
    #expect(state.canSubmit(.text) == (mode == .textOnly))
    #expect(state.canEdit == (mode == .textOnly))
  }

  @Test func incompleteAudioIsPlayableButNeverSubmitted() throws {
    // given
    var state = ComposerState(mode: .textAndAudio(.directActions))
    let id = try state.record()
    state.stop(id)

    // when
    state.send(.audioReady(id, duration: 1, complete: false, error: .insufficientStorage))
    state.send(.recognized(id, .final("At seven.")))

    // then
    #expect(state.offersPlayback)
    #expect(state.confirm(.audio).isEmpty)
    #expect(!state.canSubmit(.text))
    state.send(.action(.editor(.openEditor(0))))
    #expect(state.canSubmit(.text))
  }
}

// MARK: - Scripted events

extension ComposerState {
  init(mode: SubmissionMode) {
    self.init()
    configuration.submissionMode = mode
  }

  mutating func send(_ event: ComposerEvent) {
    _ = transition(event)
  }

  mutating func confirm(_ format: MessageFormat) -> [ComposerEffect] {
    transition(.action(.submit(format) { _ in Issue.record("Unexpected execution") }))
  }

  mutating func record() throws -> UUID {
    send(.action(.capture(.start)))
    let id = try #require(pendingStart)
    let recognition: RecognitionState = allowsText ? .listening : .disabled
    send(.action(.capture(.started(id, recognition: recognition))))
    return id
  }

  mutating func stop(_ id: UUID) {
    send(.action(.capture(.pause)))
    send(.action(.capture(.stopped(id))))
  }

  mutating func readyAudio(_ id: UUID) {
    send(.audioReady(id, duration: 2, complete: true, error: nil))
  }

  mutating func review() throws -> UUID {
    let id = try record()
    stop(id)
    readyAudio(id)
    send(.recognized(id, .final("At seven.")))
    send(.transcriptVisible(id))
    return id
  }
}

extension Array where Element == ComposerEffect {
  var submittedTexts: [String] {
    compactMap { effect in
      guard case .submit(_, let text, _) = effect else {
        return nil
      }

      return text
    }
  }
}
