#if canImport(UIKit)
  import Testing
  import UIKit

  @testable import VoiceComposer

  @MainActor
  struct HardwareKeyboardTests {
    @Test func thePanelHoldsTheFocusFromTheFirstTakeUntilTheDraftLeaves() throws {
      // given
      let fixture = try PanelFixture()
      let surface = fixture.surface
      #expect(!surface.isFirstResponder)

      // when
      surface.perform(.capture)
      #expect(surface.isFirstResponder)
      fixture.session.pause()
      #expect(surface.isFirstResponder)
      fixture.session.discard()

      // then
      #expect(!surface.isFirstResponder)
    }

    @Test(arguments: [MessageFormat.text, .audio])
    func commandReturnSendsThePrimaryFormat(primary: MessageFormat) throws {
      // given
      let fixture = try PanelFixture()
      let receiver = Receiver()
      fixture.panel.delegate = receiver
      let surface = fixture.surface
      fixture.panel.configuration.submissionMode = .textAndAudio(primary: primary)
      surface.perform(.capture)
      let id = try #require(fixture.session.state.voice?.attempt)
      fixture.session.pause()
      fixture.session.send(.recognized(attempt: id, update: .final("At seven.")))
      fixture.session.send(.transcriptVisible(attempt: id))

      // when
      let command = try #require(
        surface.keyCommands?.first { $0.input == "\r" && $0.modifierFlags == .command }
      )
      _ = surface.perform(command.action)

      // then
      let button = primary == .text ? surface.actions.submitText : surface.actions.submitAudio
      #expect(fixture.session.phase == .submitting)
      #expect(surface.submission.source === button)
    }

    @Test func escapeEndsTheTakeAndKeepsIt() throws {
      // given
      let fixture = try PanelFixture()
      let surface = fixture.surface
      surface.perform(.capture)

      // when
      let command = try #require(
        surface.keyCommands?.first { $0.input == UIKeyCommand.inputEscape }
      )
      _ = surface.perform(command.action)

      // then
      #expect(fixture.session.phase == .reviewing)
      #expect(surface.keyCommands?.contains { $0.input == UIKeyCommand.inputEscape } == false)
    }

    @Test(arguments: [("At seven.", false), ("At seven!", true)])
    func proofreadingATranscriptDoesNotRaiseTheKeyboard(result: String, opensEditor: Bool) throws {
      // given
      let fixture = try PanelFixture()
      let surface = fixture.surface
      let session = fixture.session
      fixture.media.offersEnhancement = true
      surface.perform(.capture)
      let attempt = try #require(session.state.voice?.attempt)
      session.pause()
      session.send(.recognized(attempt: attempt, update: .final("At seven.")))
      session.send(.transcriptVisible(attempt: attempt))

      // when
      surface.perform(.enhance)
      let id = try #require(session.state.editor.request)
      #expect(!surface.track.isHidden)
      #expect(!surface.track.isEnabled)
      #expect(!surface.actions.enhance.isHidden)
      session.send(.action(.editor(.enhanced(id: id, text: result))))
      surface.layoutIfNeeded()

      // then
      #expect(surface.isFirstResponder)
      #expect(surface.field.text == result)
      #expect(surface.track.isHidden == opensEditor)
    }

    @Test func unchangedTextKeepsTheEditorSelection() throws {
      // given
      let fixture = try PanelFixture()
      let surface = fixture.surface
      let field = surface.field
      fixture.media.offersEnhancement = true
      fixture.panel.text = "At seven."
      try #require(field.becomeFirstResponder())
      field.selectedRange = NSRange(location: 3, length: 5)

      // when
      surface.perform(.enhance)
      let id = try #require(fixture.session.state.editor.request)
      fixture.session.send(.action(.editor(.enhanced(id: id, text: "At seven."))))

      // then
      #expect(field.isFirstResponder)
      #expect(field.selectedRange == NSRange(location: 3, length: 5))
      #expect(!surface.status.isHidden)
    }
  }

  @MainActor
  private final class Receiver: VoiceComposerViewDelegate {
    func voiceComposerView(
      _ view: VoiceComposerView,
      submit output: VoiceComposerOutput
    ) async throws {}
  }
#endif
