import Foundation
import Testing

@testable import VoiceComposer

struct EnhancementResultTests {
  @Test func unchangedTranscriptKeepsThePausedRecording() throws {
    // given
    var state = ComposerState()
    let attempt = try state.review()
    state.send(.action(.player(.seek(position: 0.5))))
    state.send(.action(.player(.togglePlayback)))

    // when
    state.send(.action(.editor(.enhance)))
    let id = try #require(state.editor.request)
    #expect(state.phase == .enhancing)
    #expect(state.showsPlayer)
    #expect(!state.canResume)
    #expect(!state.canSubmit(.audio))
    #expect(!state.canSubmit(.text))

    let effects = state.transition(.action(.editor(.enhanced(id: id, text: "At seven."))))

    // then
    #expect(effects.isEmpty)
    #expect(state.phase == .reviewing)
    #expect(state.voice?.attempt == attempt)
    #expect(state.position == 0.5)
    #expect(state.offersPlayback)
    #expect(state.canSubmit(.audio))
    #expect(state.canSubmit(.text))
    #expect(state.editor.reveal == nil)
    #expect(state.notice == nil)
    #expect(state.status == .noChanges)
  }

  @Test func punctuationIsUndoableAfterAnUnchangedResult() throws {
    // given
    var state = ComposerState()
    let selection = NSRange(location: 1, length: 2)
    state.send(.action(.editor(.edit("Hello", selection: selection, composing: false))))
    state.send(.action(.editor(.enhance)))
    let first = try #require(state.editor.request)
    state.send(.action(.editor(.enhanced(id: first, text: "Hello!"))))
    #expect(state.editor.reveal?.text == "Hello!")
    state.send(.action(.editor(.revealed(id: first))))

    // when
    state.send(.action(.editor(.edit("Hello!", selection: selection, composing: false))))
    state.send(.action(.editor(.enhance)))
    let second = try #require(state.editor.request)
    let effects = state.transition(.action(.editor(.enhanced(id: second, text: "Hello!"))))

    // then
    #expect(effects.isEmpty)
    #expect(state.phase == .editing)
    #expect(state.editor.selection == selection)
    #expect(state.canUndoEnhancement)
    state.send(.action(.editor(.undoEnhancement)))
    #expect(state.editor.text == "Hello")
    #expect(state.editor.selection == selection)
    #expect(state.status == nil)
    #expect(!state.canUndoEnhancement)
  }

  @Test(arguments: [nil, "", " \n"] as [String?])
  func failedOrBlankReplyKeepsTheRecordingAndReportsAnError(_ result: String?) throws {
    // given
    var state = ComposerState()
    _ = try state.review()
    state.send(.action(.editor(.enhance)))
    let id = try #require(state.editor.request)

    // when
    state.send(.action(.editor(.enhanced(id: id, text: result))))

    // then
    #expect(state.phase == .reviewing)
    #expect(state.canSubmit(.audio))
    #expect(state.notice == .failure(.enhancementFailed))
    #expect(state.status == .enhancementFailed)
  }

  @Test func feedbackExpiresOnlyForTheMatchingRequest() throws {
    // given
    var state = ComposerState()
    state.send(.externalText("Hi"))
    state.send(.action(.editor(.enhance)))
    let first = try #require(state.editor.request)
    state.send(.action(.editor(.enhanced(id: first, text: "Hi"))))

    // when
    state.send(.action(.editor(.enhance)))
    #expect(state.status == nil)
    let second = try #require(state.editor.request)
    state.send(.action(.editor(.enhanced(id: second, text: "Hi"))))
    state.send(.action(.editor(.dismissNoChanges(id: first))))

    // then
    #expect(state.status == .noChanges)
    state.send(.action(.editor(.dismissNoChanges(id: second))))
    #expect(state.status == nil)
  }
}
