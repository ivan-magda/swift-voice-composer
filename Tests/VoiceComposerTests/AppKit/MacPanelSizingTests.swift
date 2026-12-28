#if os(macOS)
  import AppKit
  import Testing

  @testable import VoiceComposer

  /// The host decides on its own controls and on how long a take may last.
  @MainActor
  struct MacPanelSizingTests {
    @Test(arguments: [2.0, 754, 36_000])
    func longTakesKeepRoomForTheirDigits(duration: TimeInterval) throws {
      // given
      let surface = try ComposerWindow().surface
      var state = ComposerState()
      _ = try state.record()
      surface.display(state)
      surface.layoutSubtreeIfNeeded()

      // when
      state.voice?.duration = duration
      surface.display(state)
      surface.layoutSubtreeIfNeeded()

      // then
      #expect(surface.time.frame.width >= surface.time.intrinsicContentSize.width)
      #expect(surface.track.frame.minX >= surface.time.frame.maxX)
    }

    @Test(arguments: [SubmitButtonStyle.iconOnly, .titleAndIcon], [326.0, 536])
    func buttonsStandApartInsideTheCard(style: SubmitButtonStyle, width: CGFloat) throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      fixture.window.setContentSize(NSSize(width: width + 24, height: 500))
      fixture.bar.configuration.submitButtonStyle = style

      // when
      try fixture.review()
      fixture.content.layoutSubtreeIfNeeded()

      // then
      let buttons = surface.buttons
      let row = [buttons.remove, buttons.submitAudio, buttons.capture, buttons.submitText]
      let frames = [row[0].frame, surface.playback.frame] + row.dropFirst().map(\.frame)
      for (left, right) in zip(frames, frames.dropFirst()) {
        #expect(left.maxX < right.minX)
      }

      for frame in frames {
        #expect(surface.bubble.frame.contains(frame))
      }
    }

    @Test
    func firstEditKeepsTheCardInPlaceAndUndoRestoresOnlyText() throws {
      // given
      let fixture = try ComposerWindow()
      try fixture.review()
      fixture.surface.buttons.edit.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()
      let field = fixture.surface.field
      let card = fixture.surface.bubble.frame
      let column = field.frame.width

      // when
      field.insertText("One ", replacementRange: field.selectedRange())
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(!fixture.session.state.canReturn)
      #expect(fixture.surface.bubble.frame == card)
      #expect(field.frame.width == column)

      // when
      field.breakUndoCoalescing()
      #expect(field.undoManager?.canUndo == true)
      field.undoManager?.undo()

      // then
      #expect(field.string == "Meet me at seven.")
      #expect(fixture.bar.text == "Meet me at seven.")
      #expect(!fixture.session.state.canReturn)
    }

    @Test
    func aWideAccessoryKeepsItsContentWidth() throws {
      // given
      let fixture = try ComposerWindow()
      let buttons = (0..<2).map { _ in
        let button = NSView()
        button.widthAnchor.constraint(equalToConstant: 60).isActive = true
        return button
      }

      let stack = NSStackView(views: buttons)
      stack.spacing = 0

      // when
      fixture.bar.trailingView = stack
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(stack.frame.width == 120)
      #expect(fixture.surface.bubble.frame.contains(stack.frame))
      #expect(stack.frame.maxX < fixture.surface.buttons.capture.frame.minX)
    }
  }
#endif
