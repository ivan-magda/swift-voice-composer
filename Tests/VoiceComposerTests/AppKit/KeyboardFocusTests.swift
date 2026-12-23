#if os(macOS)
  import AppKit
  import Testing

  @testable import VoiceComposer

  /// Focus that leaves a disabled button must never reach the host's document.
  @MainActor
  @Suite(.serialized)
  struct KeyboardFocusTests {
    @Test(arguments: [true, false])
    func submittingATypedDraftReturnsFocusToTheField(accepts: Bool) throws {
      // given
      let fixture = try ComposerWindow()
      let document = addDocument(to: fixture)
      let receiver = Receiver()
      fixture.bar.delegate = receiver
      fixture.bar.text = "Hello"
      fixture.window.makeFirstResponder(fixture.surface.buttons.submitText)

      // when
      fixture.surface.buttons.submitText.performClick(nil)
      let attempt = try #require(fixture.session.state.submission)
      #expect(fixture.window.firstResponder !== document)
      fixture.session.send(.submitted(id: attempt, result: accepts ? .accepted : .rejected))

      // then
      #expect(fixture.window.firstResponder === fixture.surface.field)
    }

    @Test(arguments: [true, false])
    func submittingARecordingReturnsFocusToItsControls(accepts: Bool) throws {
      // given
      let fixture = try ComposerWindow()
      let document = addDocument(to: fixture)
      let receiver = Receiver()
      fixture.bar.delegate = receiver
      try fixture.review()
      let buttons = fixture.surface.buttons
      try #require(fixture.window.firstResponder === buttons.play)

      // when
      buttons.submitText.performClick(nil)
      let attempt = try #require(fixture.session.state.submission)
      #expect(fixture.window.firstResponder !== document)
      fixture.session.send(.submitted(id: attempt, result: accepts ? .accepted : .rejected))

      // then
      #expect(fixture.window.firstResponder === (accepts ? buttons.capture : buttons.play))
    }

    @Test
    func closingTheWindowKeepsCharactersStillBeingComposed() throws {
      // given
      let fixture = try ComposerWindow()
      fixture.window.isReleasedWhenClosed = false

      fixture.bar.text = "hello "
      fixture.surface.field.setMarkedText(
        "nihon",
        selectedRange: NSRange(location: 5, length: 0),
        replacementRange: NSRange(location: 6, length: 0)
      )
      #expect(fixture.session.state.editor.isComposing)

      // when
      fixture.window.close()

      // then
      #expect(fixture.session.state.editor.text == "hello nihon")
    }

    @Test
    func theSameKeyStartsAndPausesPlayback() throws {
      // given
      let fixture = try ComposerWindow()
      _ = addDocument(to: fixture)
      try fixture.review()
      let play = fixture.surface.buttons.play
      try #require(fixture.window.firstResponder === play)

      // when
      play.performClick(nil)
      fixture.beginPlayback()

      // then
      #expect(fixture.window.firstResponder === play)
      play.performClick(nil)
      #expect(fixture.session.state.playback == .stopped)
    }
  }

  // MARK: - Host

  extension KeyboardFocusTests {
    private func addDocument(to fixture: ComposerWindow) -> NSTextView {
      let document = NSTextView(usingTextLayoutManager: true)
      document.frame = NSRect(x: 0, y: 500, width: 200, height: 50)
      fixture.content.addSubview(document)
      fixture.window.recalculateKeyViewLoop()
      return document
    }
  }

  /// Keeps the submission pending until the test decides.
  private final class Receiver: VoiceComposerViewDelegate {
    func voiceComposerView(
      _ view: VoiceComposerView,
      submit output: VoiceComposerOutput
    ) async throws {
      try await Task.sleep(for: .seconds(60))
    }
  }
#endif
