#if os(macOS)
  import AppKit
  import Testing

  @testable import VoiceComposer

  @MainActor
  struct AppKitComposerTests {
    @Test
    func clickingATranscriptMovesFocusAndRestoringReturnsIt() throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      try fixture.review()
      let field = surface.field
      let point = NSPoint(x: 45, y: 15)
      let location = field.convert(point, to: nil)
      let click = try #require(
        NSEvent.mouseEvent(
          with: .leftMouseDown,
          location: location,
          modifierFlags: [],
          timestamp: 0,
          windowNumber: fixture.window.windowNumber,
          context: nil,
          eventNumber: 1,
          clickCount: 1,
          pressure: 1
        )
      )

      // when
      let hit = try #require(fixture.content.hitTest(location))
      hit.mouseDown(with: click)
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(fixture.session.phase == .editing)
      #expect(fixture.window.firstResponder === field)
      #expect((1...7).contains(field.selectedRange().location))
      #expect(!surface.buttons.restore.isHidden)
      #expect(field.textLayoutManager != nil)

      surface.buttons.restore.performClick(nil)
      #expect(fixture.window.firstResponder === surface.buttons.play)
      #expect(fixture.session.phase == .reviewing)
      #expect(surface.hitTest(NSPoint(x: 12, y: 300)) == nil)
    }

    @Test
    func multilineInputResizesTheBarWithoutMovingTheCaret() throws {
      // given
      let fixture = try ComposerWindow()
      let field = fixture.surface.field
      let initial = fixture.bar.intrinsicContentSize.height
      fixture.window.makeFirstResponder(field)

      // when
      field.insertText("One\nTwo\nThree", replacementRange: field.selectedRange())
      field.setSelectedRange(NSRange(location: 4, length: 3))
      fixture.window.setContentSize(NSSize(width: 350, height: 420))
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(fixture.bar.text == "One\nTwo\nThree")
      #expect(fixture.bar.intrinsicContentSize.height > initial)
      #expect(fixture.window.firstResponder === field)
      #expect(field.selectedRange() == NSRange(location: 4, length: 3))
    }

    @Test
    func unconfirmedInputDoesNotRetireAudio() throws {
      // given
      let fixture = try ComposerWindow()
      try fixture.review()
      fixture.surface.buttons.edit.performClick(nil)
      let field = fixture.surface.field

      // when
      field.setMarkedText(
        "未",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: field.selectedRange()
      )

      // then
      #expect(field.hasMarkedText())
      #expect(fixture.session.state.canReturn)
      #expect(!fixture.session.state.canSubmit(.text))
      field.unmarkText()
      #expect(!fixture.session.state.canReturn)
      #expect(fixture.bar.text.hasPrefix("未"))
    }

    @Test
    func externalReplacementClearsUndoHistory() throws {
      // given
      let fixture = try ComposerWindow()
      let field = fixture.surface.field
      fixture.window.makeFirstResponder(field)
      field.insertText("One", replacementRange: field.selectedRange())
      field.insertText("Two", replacementRange: field.selectedRange())
      field.breakUndoCoalescing()
      #expect(field.undoManager?.canUndo == true)

      // when
      fixture.bar.text = "Next"
      field.undoManager?.undo()

      // then
      #expect(fixture.bar.text == "Next")
      #expect(field.string == "Next")
    }

    @Test
    func noAudioReturnAfterUndo() throws {
      // given
      let fixture = try ComposerWindow()
      try fixture.review()
      fixture.surface.buttons.edit.performClick(nil)
      let field = fixture.surface.field
      field.insertText("One ", replacementRange: field.selectedRange())
      field.breakUndoCoalescing()
      #expect(!fixture.session.state.canReturn)

      // when
      #expect(field.undoManager?.canUndo == true)
      field.undoManager?.undo()

      // then
      #expect(field.string == "Meet me at seven.")
      #expect(fixture.bar.text == "Meet me at seven.")
      #expect(!fixture.session.state.canReturn)
    }

    @Test
    func hidingThePanelResignsTheEditor() throws {
      // given
      let fixture = try ComposerWindow()
      let field = fixture.surface.field
      fixture.window.makeFirstResponder(field)
      field.insertText("A draft", replacementRange: field.selectedRange())

      // when
      fixture.bar.isHidden = true

      // then
      #expect(fixture.window.firstResponder !== field)
      #expect(fixture.surface.superview == nil)
      #expect(fixture.bar.text == "A draft")
    }

    @Test(arguments: [
      SubmissionMode.textAndAudio(.directActions),
      .textAndAudio(.formatPicker(defaultFormat: .audio)), .audioOnly,
    ])
    func secondPauseClickCannotReachSubmit(mode: SubmissionMode) throws {
      // given
      let fixture = try ComposerWindow()
      fixture.bar.configuration.submissionMode = mode
      let action = fixture.surface.buttons.capture
      action.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()
      let center = NSPoint(x: action.bounds.midX, y: action.bounds.midY)
      let click = action.convert(center, to: fixture.content)

      // when
      action.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(fixture.content.hitTest(click) !== fixture.surface.buttons.submit)
      #expect(fixture.surface.buttons.submit.frame.intersects(action.frame) == false)
    }

    @Test
    func discardingMarkedTextCannotRestoreItLater() throws {
      // given
      let fixture = try ComposerWindow()
      let field = fixture.surface.field
      fixture.window.makeFirstResponder(field)
      field.insertText("A draft", replacementRange: field.selectedRange())
      field.setMarkedText(
        "未",
        selectedRange: NSRange(location: 1, length: 0),
        replacementRange: field.selectedRange()
      )

      // when
      fixture.session.discard()
      field.unmarkText()

      // then
      #expect(field.string.isEmpty)
      #expect(!fixture.session.hasDraft)
    }

    @Test
    func textAcceptanceKeepsTheOriginalColumnAndHidesAccessories() throws {
      // given
      let fixture = try ComposerWindow()
      fixture.bar.configuration.submissionMode = .textAndAudio(.directActions)
      let button = NSButton()
      fixture.bar.leadingView = button
      try fixture.review()
      fixture.surface.buttons.edit.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()
      let column = fixture.surface.bubble.frame

      // when
      fixture.session.send(.action(.submit(.text) { _ in }))
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(fixture.session.phase == .submitting)
      #expect(fixture.surface.bubble.frame == column)
      #expect(button.isHidden)
    }

    @Test
    func closingARetainedWindowPausesCaptureWithoutLosingTheDraft() throws {
      // given
      let fixture = try ComposerWindow()
      fixture.window.isReleasedWhenClosed = false
      fixture.surface.buttons.capture.performClick(nil)
      try #require(fixture.session.phase == .recording)

      // when
      fixture.window.close()

      // then
      #expect(fixture.session.phase == .reviewing)
      #expect(fixture.session.state.canPlay)
      #expect(fixture.session.observer === fixture.bar)
    }

    @Test(.timeLimit(.minutes(1)))
    func removingAWindowFromTheScreenPausesCapture() async throws {
      // given
      let fixture = try ComposerWindow()
      fixture.window.isReleasedWhenClosed = false
      fixture.window.orderFrontRegardless()
      defer { fixture.window.close() }
      let changes = NotificationCenter.default.notifications(
        named: NSWindow.didChangeOcclusionStateNotification,
        object: fixture.window
      )
      fixture.surface.buttons.capture.performClick(nil)
      try #require(fixture.session.phase == .recording)

      // when
      fixture.window.orderOut(nil)
      for await _ in changes.map({ _ in true }) where !fixture.window.isVisible {
        break
      }

      // then
      #expect(fixture.session.phase == .reviewing)
      #expect(fixture.session.state.canPlay)
    }

    @Test
    func delayedAudioAndSubmissionLeaveDocumentFocusAlone() throws {
      // given
      let fixture = try ComposerWindow()
      let document = NSTextView(usingTextLayoutManager: true)
      fixture.content.addSubview(document)
      fixture.surface.buttons.capture.performClick(nil)
      let id = try #require(fixture.session.state.voice?.attempt)
      fixture.window.makeFirstResponder(document)

      // when
      fixture.session.pause()
      fixture.session.send(.recognized(id, .final("Meet me at seven.")))
      fixture.session.send(.transcriptVisible(id))

      // then
      #expect(fixture.window.firstResponder === document)
      fixture.session.send(.action(.submit(.text) { _ in }))
      let attempt = try #require(fixture.session.state.submission)
      fixture.window.makeFirstResponder(document)
      fixture.session.send(.submitted(attempt, .accepted))
      #expect(fixture.window.firstResponder === document)
    }

    @Test
    func seekingWhilePlayingDoesNotRelinquishTheSlider() throws {
      // given
      let fixture = try ComposerWindow()
      try fixture.review()
      let track = fixture.surface.track
      fixture.surface.buttons.play.performClick(nil)
      fixture.beginPlayback()
      fixture.window.makeFirstResponder(track)
      try #require(fixture.window.firstResponder === track)

      // when
      track.doubleValue = 1
      track.sendAction(track.action, to: track.target)
      fixture.beginPlayback()

      // then
      #expect(fixture.window.firstResponder === track)
      #expect(fixture.session.state.position == 1)
      track.doubleValue = 1.5
      track.sendAction(track.action, to: track.target)
      fixture.beginPlayback()
      #expect(fixture.window.firstResponder === track)
      #expect(fixture.session.state.position == 1.5)
    }

    @Test
    func finishedWordColorsFollowWindowAppearance() async throws {
      // given
      let field = TranscriptField(usingTextLayoutManager: true)
      field.prepare()
      field.appearance = NSAppearance(named: .aqua)

      // when
      await withCheckedContinuation { continuation in
        field.displaySuggestion(Suggestion(id: UUID(), text: "Voice")) {
          continuation.resume()
        }
      }

      // then
      let color = field.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil)
      let text = try #require(color as? NSColor)
      let light = try #require(NSAppearance(named: .aqua))
      let dark = try #require(NSAppearance(named: .darkAqua))
      light.performAsCurrentDrawingAppearance {
        let brightness = text.usingColorSpace(.sRGB)?.brightnessComponent ?? 1
        #expect(brightness < 0.5)
      }
      dark.performAsCurrentDrawingAppearance {
        let brightness = text.usingColorSpace(.sRGB)?.brightnessComponent ?? 0
        #expect(brightness > 0.5)
      }
    }
  }

  // MARK: - Window fixture

  @MainActor
  struct ComposerWindow {
    let window: NSWindow
    let content: NSView
    let surface: ComposerSurface
    let bar: VoiceComposerView
    let session = VoiceComposerSession(media: MediaScript())

    init() throws {
      _ = NSApplication.shared
      window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
        styleMask: .borderless,
        backing: .buffered,
        defer: false
      )
      content = try #require(window.contentView)
      bar = VoiceComposerView(overlayContainer: content, session: session)
      bar.translatesAutoresizingMaskIntoConstraints = false
      content.addSubview(bar)
      NSLayoutConstraint.activate([
        bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
        bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        bar.bottomAnchor.constraint(equalTo: content.bottomAnchor),
      ])

      surface = try #require(content.subviews.compactMap { $0 as? ComposerSurface }.first)
      content.layoutSubtreeIfNeeded()
    }

    func beginPlayback() {
      guard case .starting(let id) = session.state.playback else {
        Issue.record("Expected a pending playback attempt")
        return
      }

      session.send(.action(.player(.playbackStarted(id))))
    }

    func review() throws {
      surface.buttons.capture.performClick(nil)
      let id = try #require(session.state.voice?.attempt)
      session.pause()
      session.send(.recognized(id, .final("Meet me at seven.")))
      session.send(.transcriptVisible(id))
      content.layoutSubtreeIfNeeded()
    }
  }
#endif
