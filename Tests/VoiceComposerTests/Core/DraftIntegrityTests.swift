import Foundation
import Testing

@testable import VoiceComposer

struct DraftIntegrityTests {
  @Test func aFailedDownloadDoesNotAskForReviewOfNonexistentText() throws {
    // given
    var state = ComposerState()
    let take = try state.record()
    state.send(.recognized(attempt: take, update: .downloadingModel(percent: 5)))
    state.stop(attempt: take)
    state.readyAudio(attempt: take)

    // when
    state.send(.recognized(attempt: take, update: .failed("", .installationFailed)))

    // then
    #expect(state.status == .recognitionUnavailable)
    #expect(state.canSubmit(.audio))
    #expect(state.canEdit)
  }

  @Test func aTimeoutStillOffersReviewWhenWordsArrived() throws {
    // given
    var state = ComposerState()
    let take = try state.record()
    state.send(.recognized(attempt: take, update: .partial("Meet me")))
    state.stop(attempt: take)
    state.readyAudio(attempt: take)

    // when
    state.send(.recognized(attempt: take, update: .timedOut))

    // then
    #expect(state.voice?.transcript == "Meet me")
    #expect(state.status == .recognitionTimedOut)
  }

  @Test(arguments: ["", "   "])
  func emptyAppendRequiresManualReview(suffix: String) throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    let take = try state.record()
    state.stop(attempt: take)
    state.readyAudio(attempt: take)

    // when
    state.send(.recognized(attempt: take, update: .final(suffix)))

    // then
    #expect(state.voice?.transcript == "At seven.")
    #expect(state.voice?.recognition == .incomplete)
    #expect(!state.canEnhance)
    #expect(state.confirm(.text).isEmpty)
    #expect(state.offersPlayback)
  }

  @Test func aSilentTakeSaysThatNoWordsWereHeard() throws {
    // given
    var state = ComposerState()
    let take = try state.record()
    state.stop(attempt: take)
    state.readyAudio(attempt: take)

    // when
    let effects = state.transition(.recognized(attempt: take, update: .final("")))

    // then
    #expect(effects.isEmpty)
    #expect(state.status == .noSpeech)
    #expect(state.prompt == .placeholder)
    #expect(state.canEdit)
  }

  @Test func anInterruptionPausesPlaybackWhereItWas() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.player(.togglePlayback)))
    guard case .starting(let attempt) = state.playback else {
      Issue.record("Playback must start")
      return
    }

    state.send(.action(.player(.playbackStarted(id: attempt))))
    state.send(.action(.player(.playbackProgress(id: attempt, position: 1.2))))

    // when
    let effects = state.transition(.action(.player(.playbackEnded(id: attempt, end: .interrupted))))

    // then
    #expect(effects.isEmpty)
    #expect(!state.isPlaying)
    #expect(state.position == 1.2)
    #expect(state.status == nil)
  }

  @Test(arguments: [VoiceComposerError.playbackFailed, .audioAccessDenied])
  func anotherAttemptToPlayDropsTheOldFailure(error: VoiceComposerError) throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.player(.togglePlayback)))
    guard case .starting(let attempt) = state.playback else {
      Issue.record("Playback must start")
      return
    }

    state.send(.action(.player(.playbackEnded(id: attempt, end: .failed(error)))))
    try #require(state.status == error.label)

    // when
    state.send(.action(.player(.togglePlayback)))

    // then
    #expect(state.status == nil)
  }

  @Test func aTakeWithoutTranscriptionRequiresManualReview() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.configuration.submissionMode = .audioOnly
    let silent = try state.record()
    state.stop(attempt: silent)
    state.readyAudio(attempt: silent)
    state.configuration.submissionMode = .textAndAudio()
    let last = try state.record()
    state.stop(attempt: last)
    state.readyAudio(attempt: last)

    // when
    state.send(.recognized(attempt: last, update: .final("Bye.")))
    state.send(.transcriptVisible(attempt: last))

    // then
    #expect(state.voice?.transcript == "At seven. Bye.")
    #expect(state.voice?.recognition == .incomplete)
    #expect(state.confirm(.text).isEmpty)
  }

  @Test func brokenCaptureCannotCertifyThePartOfSpeechThatReachedDisk() throws {
    // given
    var state = ComposerState()
    let take = try state.record()
    state.stop(attempt: take)

    // when
    state.send(.audioReady(attempt: take, duration: 2, complete: false, error: .recordingFailed))
    state.send(.recognized(attempt: take, update: .final("Meet at")))

    // then
    #expect(state.voice?.recognition == .incomplete)
    #expect(state.confirm(.text).isEmpty)
    #expect(state.offersPlayback)
    state.send(.action(.editor(.openEditor(offset: 0))))
    #expect(state.canReturn)
  }

  @Test func finalTextCannotBeConfirmedWhileItsLastWordIsHidden() throws {
    // given
    var state = ComposerState()
    let take = try state.record()
    state.send(.recognized(attempt: take, update: .partial("Meet at")))
    state.stop(attempt: take)
    state.readyAudio(attempt: take)

    // when
    state.send(.recognized(attempt: take, update: .final("Meet at seven.")))

    // then
    #expect(!state.canEdit)
    #expect(!state.canEnhance)
    #expect(state.confirm(.text).isEmpty)
    #expect(state.offersPlayback)
    state.send(.transcriptVisible(attempt: UUID()))
    #expect(!state.canSubmit(.text))
    state.send(.transcriptVisible(attempt: take))
    #expect(state.confirm(.text).submittedTexts == ["Meet at seven."])
  }

  @Test func undoImprovementAfterManualEditingDoesNotRestoreAudio() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.editor(.openEditor(offset: 0))))
    let caret = NSRange(location: 3, length: 0)
    state.send(.action(.editor(.edit("At eight", selection: caret, composing: false))))
    state.send(.action(.editor(.enhance)))
    let id = try #require(state.editor.request)
    state.send(.action(.editor(.enhanced(id: id, text: "At 8."))))
    state.send(.action(.editor(.revealed(id: id))))

    // when
    #expect(state.canUndoEnhancement)
    state.send(.action(.editor(.undoEnhancement)))

    // then
    #expect(!state.canUndoEnhancement)
    #expect(state.editor.selection == caret)
    #expect(!state.canReturn)
    #expect(state.confirm(.text).submittedTexts == ["At eight"])
  }

  @Test(arguments: [(1.00001, false), (1.00005, true)])
  func resumeAfterAGapRequiresRoomForAWholeFrame(limit: TimeInterval, canResume: Bool) throws {
    // given
    var state = ComposerState(mode: .textOnly)
    state.configuration.maximumRecordingDuration = limit
    let id = try state.record()
    state.stop(attempt: id)

    // when
    state.send(.audioReady(attempt: id, duration: 1, complete: false, error: .recordingFailed))
    state.send(.recognized(attempt: id, update: .final("The station.")))

    // then
    #expect(state.canResume == canResume)
  }

  @Test func audioOnlyDoesNotAppendToPermanentlyBrokenAudio() throws {
    // given
    var state = ComposerState(mode: .audioOnly)
    let id = try state.record()
    state.stop(attempt: id)

    // when
    state.send(.audioReady(attempt: id, duration: 1, complete: false, error: .recordingFailed))

    // then
    #expect(state.offersPlayback)
    #expect(!state.canResume)
    #expect(state.confirm(.audio).isEmpty)
    #expect(state.transition(.action(.capture(.start))).isEmpty)
  }
}
