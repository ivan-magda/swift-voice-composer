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

    @Test(arguments: [MessageFormat.text, .audio])
    func returnSendsAFormatOnlyWhileThePanelHasTheFocus(format: MessageFormat) throws {
      // given
      let fixture = try ComposerWindow()
      let receiver = Receiver()
      fixture.bar.delegate = receiver
      let document = NSTextView(usingTextLayoutManager: true)
      fixture.content.addSubview(document)
      try fixture.review()
      let event = try key(
        "\r",
        code: 36,
        modifiers: format == .text ? .command : [.command, .option]
      )

      // when
      fixture.window.makeFirstResponder(document)
      let whileElsewhere = fixture.surface.performKeyEquivalent(with: event)
      #expect(!whileElsewhere)
      #expect(fixture.session.phase == .reviewing)

      fixture.window.makeFirstResponder(fixture.surface.buttons.play)
      let inThePanel = fixture.surface.performKeyEquivalent(with: event)

      // then
      #expect(inThePanel)
      #expect(fixture.session.phase == .submitting)
      let buttons = fixture.surface.buttons
      let button = format == .text ? buttons.submitText : buttons.submitAudio
      #expect(button.layer?.sublayers?.contains { $0 is CAShapeLayer } == true)
    }

    @Test
    func anEarlyReturnIsKeptFromTheHost() throws {
      // given
      let fixture = try ComposerWindow()
      let receiver = Receiver()
      fixture.bar.delegate = receiver
      let document = NSTextView(usingTextLayoutManager: true)
      fixture.content.addSubview(document)
      fixture.window.makeFirstResponder(document)

      // when
      fixture.surface.buttons.capture.performClick(nil)
      let handled = fixture.surface.performKeyEquivalent(
        with: try key("\r", code: 36, modifiers: .command)
      )

      // then
      #expect(handled)
      #expect(fixture.session.phase == .recording)
    }

    @Test
    func escapeStopsARecordingStartedFromTheField() throws {
      // given
      let fixture = try ComposerWindow()
      fixture.window.makeFirstResponder(fixture.surface.field)
      fixture.surface.buttons.capture.performClick(nil)
      try #require(fixture.session.phase == .recording)

      // when
      fixture.window.sendEvent(try key("\u{1B}", code: 53))

      // then
      #expect(fixture.session.phase == .reviewing)
    }

    @Test
    func escapeLeavesAPausedRecordingToTheHost() throws {
      // given
      let fixture = try ComposerWindow()
      let host = CancelTarget()
      let cancel = NSButton(title: "Cancel", target: host, action: #selector(CancelTarget.cancel))
      cancel.keyEquivalent = "\u{1B}"
      fixture.content.addSubview(cancel)
      let escape = try key("\u{1B}", code: 53)

      // when
      fixture.surface.buttons.capture.performClick(nil)
      fixture.window.sendEvent(escape)
      let whileRecording = host.count
      try #require(fixture.session.phase == .reviewing)

      fixture.window.makeFirstResponder(fixture.surface.buttons.play)
      fixture.window.sendEvent(escape)

      // then
      #expect(whileRecording == 0)
      #expect(host.count == 1)
      #expect(fixture.session.hasDraft)
    }
  }

  // MARK: - Proofreading

  extension KeyboardFocusTests {
    @Test
    func unchangedTranscriptReturnsFocusToThePlayhead() throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      let session = fixture.session
      try fixture.review()
      fixture.window.makeFirstResponder(surface.track)
      try #require(fixture.window.firstResponder === surface.track)

      // when
      session.send(.action(.editor(.enhance)))
      let id = try #require(session.state.editor.request)
      #expect(!surface.playback.isHidden)
      #expect(!surface.track.isEnabled)
      #expect(!surface.buttons.enhance.isHidden)
      session.send(.action(.editor(.enhanced(id: id, text: "Meet me at seven."))))

      // then
      #expect(fixture.window.firstResponder === surface.track)
      #expect(surface.track.isEnabled)
      #expect(!surface.field.isEditable)
      #expect(!surface.status.isHidden)
    }

    @Test
    func unchangedTextKeepsTheEditorSelection() throws {
      // given
      let fixture = try ComposerWindow()
      let field = fixture.surface.field
      let session = fixture.session
      fixture.bar.text = "At seven."
      fixture.window.makeFirstResponder(field)
      field.setSelectedRange(NSRange(location: 3, length: 5))

      // when
      session.send(.action(.editor(.enhance)))
      let id = try #require(session.state.editor.request)
      session.send(.action(.editor(.enhanced(id: id, text: "At seven."))))

      // then
      #expect(fixture.window.firstResponder === field)
      #expect(field.selectedRange() == NSRange(location: 3, length: 5))
      #expect(!fixture.surface.status.isHidden)
    }

    @Test
    func aSuggestionRespectsFocusMovedToTheDocument() throws {
      // given
      let fixture = try ComposerWindow()
      let document = addDocument(to: fixture)
      let session = fixture.session
      try fixture.review()
      session.send(.action(.editor(.enhance)))
      let id = try #require(session.state.editor.request)

      // when
      fixture.window.makeFirstResponder(document)
      session.send(.action(.editor(.enhanced(id: id, text: "Meet me at 7."))))

      // then
      #expect(fixture.window.firstResponder === document)
      #expect(fixture.surface.field.string == "Meet me at 7.")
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

    private func key(
      _ characters: String,
      code: UInt16,
      modifiers: NSEvent.ModifierFlags = []
    ) throws -> NSEvent {
      try #require(
        NSEvent.keyEvent(
          with: .keyDown,
          location: .zero,
          modifierFlags: modifiers,
          timestamp: 0,
          windowNumber: 0,
          context: nil,
          characters: characters,
          charactersIgnoringModifiers: characters,
          isARepeat: false,
          keyCode: code
        )
      )
    }
  }

  /// Keeps the submission pending until the test decides.
  final class Receiver: VoiceComposerViewDelegate {
    func voiceComposerView(
      _ view: VoiceComposerView,
      submit output: VoiceComposerOutput
    ) async throws {
      try await Task.sleep(for: .seconds(60))
    }
  }

  @MainActor
  private final class CancelTarget: NSObject {
    private(set) var count = 0

    @objc func cancel() {
      count += 1
    }
  }
#endif
