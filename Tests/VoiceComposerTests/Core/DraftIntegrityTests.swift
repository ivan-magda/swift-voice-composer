import Foundation
import Testing

@testable import VoiceComposer

struct DraftIntegrityTests {
  @Test(arguments: ["", "   "])
  func emptyAppendRequiresManualReview(_ suffix: String) throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    let take = try state.record()
    state.stop(take)
    state.readyAudio(take)

    // when
    state.send(.recognized(take, .final(suffix)))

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
    state.stop(take)
    state.readyAudio(take)

    // when
    let effects = state.transition(.recognized(take, .final("")))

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

    state.send(.action(.player(.playbackStarted(attempt))))
    state.send(.action(.player(.playbackProgress(attempt, 1.2))))

    // when
    let effects = state.transition(.action(.player(.playbackEnded(attempt, .interrupted))))

    // then
    #expect(effects.isEmpty)
    #expect(!state.isPlaying)
    #expect(state.position == 1.2)
    #expect(state.status == nil)
  }

  @Test(arguments: [VoiceComposerError.playbackFailed, .audioAccessDenied])
  func anotherAttemptToPlayDropsTheOldFailure(_ error: VoiceComposerError) throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.player(.togglePlayback)))
    guard case .starting(let attempt) = state.playback else {
      Issue.record("Playback must start")
      return
    }

    state.send(.action(.player(.playbackEnded(attempt, .failed(error)))))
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
    state.stop(silent)
    state.readyAudio(silent)
    state.configuration.submissionMode = .textAndAudio(.directActions)
    let last = try state.record()
    state.stop(last)
    state.readyAudio(last)

    // when
    state.send(.recognized(last, .final("Bye.")))
    state.send(.transcriptVisible(last))

    // then
    #expect(state.voice?.transcript == "At seven. Bye.")
    #expect(state.voice?.recognition == .incomplete)
    #expect(state.confirm(.text).isEmpty)
  }

  @Test func brokenCaptureCannotCertifyThePartOfSpeechThatReachedDisk() throws {
    // given
    var state = ComposerState()
    let take = try state.record()
    state.stop(take)

    // when
    state.send(.audioReady(take, duration: 2, complete: false, error: .recordingFailed))
    state.send(.recognized(take, .final("Meet at")))

    // then
    #expect(state.voice?.recognition == .incomplete)
    #expect(state.confirm(.text).isEmpty)
    #expect(state.offersPlayback)
    state.send(.action(.editor(.openEditor(0))))
    #expect(state.canReturn)
  }

  @Test func finalTextCannotBeConfirmedWhileItsLastWordIsHidden() throws {
    // given
    var state = ComposerState()
    let take = try state.record()
    state.send(.recognized(take, .partial("Meet at")))
    state.stop(take)
    state.readyAudio(take)

    // when
    state.send(.recognized(take, .final("Meet at seven.")))

    // then
    #expect(!state.canEdit)
    #expect(!state.canEnhance)
    #expect(state.confirm(.text).isEmpty)
    #expect(state.offersPlayback)
    state.send(.transcriptVisible(UUID()))
    #expect(!state.canSubmit(.text))
    state.send(.transcriptVisible(take))
    #expect(state.confirm(.text).submittedTexts == ["Meet at seven."])
  }

  @Test func undoImprovementAfterManualEditingDoesNotRestoreAudio() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.editor(.openEditor(0))))
    let caret = NSRange(location: 3, length: 0)
    state.send(.action(.editor(.edit("At eight", selection: caret, composing: false))))
    state.send(.action(.editor(.enhance)))
    let id = try #require(state.editor.request)
    state.send(.action(.editor(.enhanced(id, "At 8."))))
    state.send(.action(.editor(.revealed(id))))

    // when
    #expect(state.canUndoEnhancement)
    state.send(.action(.editor(.undoEnhancement)))

    // then
    #expect(!state.canUndoEnhancement)
    #expect(state.editor.selection == caret)
    #expect(!state.canReturn)
    #expect(state.confirm(.text).submittedTexts == ["At eight"])
  }

  @Test func audioOnlyDoesNotAppendToPermanentlyBrokenAudio() throws {
    // given
    var state = ComposerState(mode: .audioOnly)
    let id = try state.record()
    state.stop(id)

    // when
    state.send(.audioReady(id, duration: 1, complete: false, error: .recordingFailed))

    // then
    #expect(state.offersPlayback)
    #expect(!state.canResume)
    #expect(state.confirm(.audio).isEmpty)
    #expect(state.transition(.action(.capture(.start))).isEmpty)
  }
}
