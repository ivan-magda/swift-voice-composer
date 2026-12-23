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
  }

  @MainActor
  private final class Receiver: VoiceComposerViewDelegate {
    func voiceComposerView(
      _ view: VoiceComposerView,
      submit output: VoiceComposerOutput
    ) async throws {}
  }
#endif
