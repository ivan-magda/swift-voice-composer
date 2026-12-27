import Foundation
import Testing

@testable import VoiceComposer

struct ComposerStateTests {
  @Test func finalWordsRequireFreshConfirmation() throws {
    // given
    var state = ComposerState()
    let segment = try state.record()
    state.send(.recognized(attempt: segment, update: .partial("Meet at se")))
    state.send(.recognized(attempt: segment, update: .partial("Meet at seven")))

    // when
    #expect(state.confirm(.text).isEmpty)
    state.stop(attempt: segment)
    state.readyAudio(attempt: segment)
    #expect(state.offersPlayback)
    #expect(!state.canResume)
    #expect(state.confirm(.text).isEmpty)
    #expect(state.transition(.action(.editor(.openEditor(offset: 2)))).isEmpty)
    #expect(state.transition(.action(.editor(.enhance))).isEmpty)

    let effects = state.transition(
      .recognized(attempt: segment, update: .final("Meet at seven by the station."))
    )

    // then
    #expect(effects.isEmpty)
    state.send(.transcriptVisible(attempt: segment))
    #expect(state.phase == .reviewing)
    #expect(state.canResume)
    #expect(state.confirm(.text).submittedTexts == ["Meet at seven by the station."])
  }

  @Test func finalTextDoesNotWaitForAudio() throws {
    // given
    var state = ComposerState()
    let id = try state.record()
    state.stop(attempt: id)

    // when
    state.send(.recognized(attempt: id, update: .final("Full\nmessage")))
    state.send(.transcriptVisible(attempt: id))

    // then
    #expect(!state.offersPlayback)
    #expect(!state.canResume)
    #expect(state.confirm(.text).submittedTexts == ["Full\nmessage"])
  }

  @Test func firstActionWinsEvenIfReceiverFails() throws {
    // given
    var state = ComposerState()
    let segment = try state.record()
    state.stop(attempt: segment)
    state.readyAudio(attempt: segment)

    // when
    #expect(state.confirm(.audio).count == 1)
    let attempt = try #require(state.submission)
    state.send(.recognized(attempt: segment, update: .final("Available on retry")))
    state.send(.transcriptVisible(attempt: segment))
    #expect(state.confirm(.text).isEmpty)
    state.send(.action(.discard))
    #expect(state.phase == .submitting)
    state.send(.submitted(id: attempt, result: .rejected))

    // then
    #expect(state.phase == .reviewing)
    #expect(state.offersPlayback)
    #expect(state.notice == .rejected)
    #expect(state.confirm(.text).submittedTexts == ["Available on retry"])
    state.send(.submitted(id: attempt, result: .accepted))
    #expect(state.phase == .submitting)
  }

  @Test func timeoutPersistsAcrossSuccessfulAppend() throws {
    // given
    var state = ComposerState()
    let first = try state.record()
    state.send(.recognized(attempt: first, update: .partial("Seven")))
    state.stop(attempt: first)
    state.readyAudio(attempt: first)
    state.send(.recognized(attempt: first, update: .timedOut))

    // when
    let second = try state.record()
    state.send(.recognized(attempt: first, update: .final("Wrong")))
    state.send(.recognized(attempt: second, update: .partial("by")))
    state.stop(attempt: second)
    state.readyAudio(attempt: second)
    state.send(.recognized(attempt: second, update: .final("by the station.")))

    // then
    #expect(state.voice?.transcript == "Seven by the station.")
    #expect(state.voice?.recognition == .incomplete)
    #expect(state.confirm(.text).isEmpty)
    #expect(!state.canEnhance)
    state.send(.action(.editor(.openEditor(offset: 0))))
    #expect(state.confirm(.text).submittedTexts == ["Seven by the station."])
  }

  @Test func aSecondSeekCountsWhilePlaybackRestarts() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.player(.togglePlayback)))

    // when
    state.send(.action(.player(.seek(position: 0.5))))
    state.send(.action(.player(.seek(position: 1))))

    // then
    #expect(state.position == 1)
    #expect(state.isPlaying)

    // when
    state.send(.action(.player(.togglePlayback)))

    // then
    #expect(!state.isPlaying)
    #expect(state.position == 1)
  }

  @Test func resumeStopsPlaybackAndOffersBothResultsAgain() throws {
    // given
    var state = ComposerState()
    let first = try state.review()
    state.send(.action(.player(.togglePlayback)))
    guard case .starting(let player) = state.playback else {
      Issue.record("Expected the player to start")
      return
    }

    state.send(.action(.player(.playbackStarted(id: player))))

    // when
    let second = try state.record()
    #expect(state.playback == .stopped)
    #expect(state.confirm(.audio).isEmpty)
    state.send(.action(.player(.playbackProgress(id: player, position: 1))))
    state.send(.recognized(attempt: first, update: .partial("Stale")))
    state.stop(attempt: second)
    state.readyAudio(attempt: second)
    state.send(.recognized(attempt: second, update: .final("By the station.")))

    // then
    #expect(state.position == 0)
    #expect(state.voice?.transcript == "At seven. By the station.")
    #expect(state.canSubmit(.audio))
  }

  @Test func cancelBeforePermissionPreservesPreviousRecording() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.capture(.start)))
    let request = try #require(state.pendingStart)

    // when
    state.send(.action(.detach))
    state.send(.action(.capture(.started(attempt: request, recognition: .preparing))))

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
    state.send(.action(.capture(.delayed(attempt: finished))))

    // then
    #expect(state.captureOffer == .resume)
    #expect(state.status == nil)

    // when
    let request = try #require(state.pendingStart)
    state.send(.action(.capture(.delayed(attempt: request))))

    // then
    #expect(state.captureOffer == .cancel)
    #expect(state.status == .preparing)
  }

  /// A percent inside the status itself would animate and announce every step of a download.
  @Test func aGrowingPercentChangesTheTextButNotTheStatus() throws {
    // given
    var state = ComposerState()
    state.send(.action(.capture(.start)))
    let id = try #require(state.pendingStart)
    state.send(.action(.capture(.started(attempt: id, recognition: .preparing))))
    state.send(.action(.capture(.delayed(attempt: id))))

    // when
    let whileRecording = [0, 40, 41, 100].map { percent in
      state.send(.recognized(attempt: id, update: .downloadingModel(percent: percent)))
      return DownloadStatus(state, percent: percent)
    }

    state.stop(attempt: id)
    let afterPause = [40, 100].map { percent in
      state.send(.recognized(attempt: id, update: .downloadingModel(percent: percent)))
      return DownloadStatus(state, percent: percent)
    }

    // then
    #expect(
      whileRecording == [
        DownloadStatus(label: .downloading, showsPercent: false),
        DownloadStatus(label: .downloading, showsPercent: true),
        DownloadStatus(label: .downloading, showsPercent: true),
        DownloadStatus(label: .loading, showsPercent: false),
      ]
    )
    // The pause already asks for the last words, so nothing else has to be named in between.
    #expect(
      afterPause == [
        DownloadStatus(label: .downloading, showsPercent: true),
        DownloadStatus(label: .finishing, showsPercent: false),
      ]
    )
  }

  /// The stream drops its oldest events when the words come faster than the panel reads them.
  @Test func wordsEndThePreparationEvenIfTheReadyEventIsLost() throws {
    // given
    var state = ComposerState()
    state.send(.action(.capture(.start)))
    let id = try #require(state.pendingStart)
    state.send(.action(.capture(.started(attempt: id, recognition: .preparing))))
    state.send(.action(.capture(.delayed(attempt: id))))
    state.send(.recognized(attempt: id, update: .downloadingModel(percent: 100)))

    // when
    state.send(.recognized(attempt: id, update: .partial("At seven")))

    // then
    #expect(state.voice?.transcript == "At seven")
    #expect(state.status == nil)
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
    var state = ComposerState()
    let id = try state.record()
    state.stop(attempt: id)

    // when
    state.send(.audioReady(attempt: id, duration: 1, complete: false, error: .insufficientStorage))
    state.send(.recognized(attempt: id, update: .final("At seven.")))

    // then
    #expect(state.offersPlayback)
    #expect(state.confirm(.audio).isEmpty)
    #expect(!state.canSubmit(.text))
    state.send(.action(.editor(.openEditor(offset: 0))))
    #expect(state.canSubmit(.text))
  }
}

private struct DownloadStatus: Equatable {
  let label: ComposerLabel?
  let showsPercent: Bool
}

extension DownloadStatus {
  init(_ state: ComposerState, percent: Int) {
    label = state.status
    showsPercent = state.statusText?.contains("\(percent)") == true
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
    send(.action(.capture(.started(attempt: id, recognition: recognition))))
    return id
  }

  mutating func stop(attempt id: UUID) {
    send(.action(.capture(.pause)))
    send(.action(.capture(.stopped(attempt: id))))
  }

  mutating func readyAudio(attempt id: UUID) {
    send(.audioReady(attempt: id, duration: 2, complete: true, error: nil))
  }

  mutating func review() throws -> UUID {
    let id = try record()
    stop(attempt: id)
    readyAudio(attempt: id)
    send(.recognized(attempt: id, update: .final("At seven.")))
    send(.transcriptVisible(attempt: id))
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
