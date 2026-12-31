import Foundation
import Testing

@testable import VoiceComposer

struct ComposerEditingTests {
  @Test func clearingASpokenDraftForgetsItsLanguageEvenWhenTheNextRecognizerCannotStart() throws {
    // given
    var state = ComposerState()
    state.configuration.locale = Locale(identifier: "en-US")
    let first = try state.record()
    state.stop(attempt: first)
    state.readyAudio(attempt: first)
    let russian = Locale(identifier: "ru-RU")
    state.send(.recognized(attempt: first, update: .final("Привет", detectedLocale: russian)))
    state.send(.transcriptVisible(attempt: first))
    state.send(.action(.editor(.openEditor(offset: 0))))
    state.input("")

    // when
    state.send(.action(.capture(.start)))
    let second = try #require(state.pendingStart)
    state.send(.action(.capture(.started(attempt: second, recognition: .incomplete))))
    state.stop(attempt: second)
    state.readyAudio(attempt: second)
    state.send(.action(.editor(.openEditor(offset: 0))))
    state.input("Hello")

    // then
    #expect(state.canEnhance)
    #expect(state.enhancementConfiguration.locale == Locale(identifier: "en-US"))
  }

  @Test func cancellationDuringRevealRestoresTheOriginalSelection() throws {
    // given
    var state = ComposerState()
    state.input("Original")
    state.send(.action(.editor(.enhance)))
    let request = try #require(state.editor.request)
    state.send(.action(.editor(.enhanced(id: request, text: "Proposal"))))

    // when
    state.send(.action(.editor(.cancelEnhancement)))
    state.send(.action(.editor(.revealed(id: request))))

    // then
    #expect(state.editor.selection == NSRange(location: 8, length: 0))
    #expect(state.confirm(.text).submittedTexts == ["Original"])
  }

  @Test func disabledEnhancementCannotRunFromTheEditor() {
    // given
    var state = ComposerState()
    state.configuration.textEnhancement = .disabled
    state.input("Original")

    // when
    let effects = state.transition(.action(.editor(.enhance)))

    // then
    #expect(effects.isEmpty)
    #expect(state.canSubmit(.text))
  }

  @Test(arguments: [false, true])
  func cancelledCompositionReleasesDeferredText(detach: Bool) {
    // given
    var state = ComposerState()
    state.input("未", composing: true)
    state.send(.externalText("From app"))

    // when
    if detach {
      state.send(.action(.detach))
    } else {
      state.input("")
    }

    // then
    #expect(state.editor.text == "From app")
    #expect(state.canSubmit(.text))
  }

  @Test func boundTextCannotBlockAnAudioOnlyComposer() {
    // given
    var state = ComposerState(mode: .audioOnly)

    // when
    state.send(.externalText("From app"))

    // then
    #expect(state.canStart)
    #expect(!state.canSubmit(.text))
  }

  @Test func selectionAndMarkedInputPreserveVoiceUntilCommit() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.editor(.openEditor(offset: 3))))

    // when
    #expect(state.canSubmit(.text))
    #expect(!state.canSubmit(.audio))
    state.input("At se", composing: true)
    #expect(state.canReturn)
    #expect(!state.canSubmit(.text))
    state.send(.action(.editor(.returnToRecording)))
    #expect(state.canSubmit(.audio))
    state.send(.action(.editor(.openEditor(offset: 3))))
    state.input("At eight.")
    state.input("At seven.")

    // then
    #expect(!state.canReturn)
    #expect(state.voice == nil)
    #expect(state.confirm(.text).submittedTexts == ["At seven."])
  }

  @Test func theNextDraftOfTheHostIsNotSpoken() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.externalText("Next"))

    // when
    state.send(.action(.editor(.openEditor(offset: 0))))
    state.input("At eight.")
    #expect(state.isSpoken)
    state.send(.action(.discard))

    // then
    #expect(state.editor.text == "Next")
    #expect(!state.isSpoken)
  }

  @Test func staleSuggestionCannotReplaceIdenticalRetypedText() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.editor(.enhance)))
    let request = try #require(state.editor.request)

    // when
    state.send(.action(.editor(.openEditor(offset: 0))))
    state.input("At eight.")
    state.input("At seven.")
    state.send(.action(.editor(.enhanced(id: request, text: "Wrong"))))

    // then
    #expect(state.phase == .editing)
    #expect(state.editor.text == "At seven.")
    #expect(!state.canReturn)
  }

  @Test func revealingSuggestionBlocksSubmitAndKeepsOriginal() throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.editor(.enhance)))
    let request = try #require(state.editor.request)

    // when
    state.send(.action(.editor(.enhanced(id: request, text: "At 7."))))
    #expect(state.confirm(.text).isEmpty)
    state.send(.action(.editor(.revealed(id: UUID()))))
    #expect(!state.canSubmit(.text))
    state.send(.action(.editor(.revealed(id: request))))
    #expect(state.canSubmit(.text))
    state.send(.action(.editor(.returnToRecording)))

    // then
    #expect(state.offersPlayback)
    #expect(state.confirm(.text).submittedTexts == ["At seven."])
  }

  @Test func delayedExternalTextWinsOnlyAfterAcceptance() throws {
    // given
    var state = ComposerState()
    state.input("  \n")
    #expect(state.confirm(.text).isEmpty)
    state.input("One\ntwo")
    #expect(state.confirm(.text).submittedTexts == ["One\ntwo"])
    let attempt = try #require(state.submission)

    // when
    state.send(.externalText("Next"))
    state.send(.submitted(id: attempt, result: .rejected))
    #expect(state.editor.text == "One\ntwo")
    _ = state.confirm(.text)
    let retry = try #require(state.submission)
    state.send(.externalText("Latest"))
    state.send(.submitted(id: retry, result: .accepted))

    // then
    #expect(state.editor.text == "Latest")
    #expect(state.canSubmit(.text))
  }
}

// MARK: - Input

extension ComposerState {
  fileprivate mutating func input(_ text: String, composing: Bool = false) {
    let selection = NSRange(location: text.utf16.count, length: 0)
    send(.action(.editor(.edit(text, selection: selection, composing: composing))))
  }
}
