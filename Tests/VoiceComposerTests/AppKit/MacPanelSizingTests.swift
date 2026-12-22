#if os(macOS)
  import AppKit
  import Testing

  @testable import VoiceComposer

  /// The host decides on its own controls and on how long a take may last.
  @MainActor
  struct MacPanelSizingTests {
    @Test(arguments: [2.0, 754, 36_000])
    func longTakesKeepRoomForTheirDigits(_ duration: TimeInterval) throws {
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

    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func playerControlsStayLightOnTheTint(_ appearance: NSAppearance.Name) throws {
      // given
      let fixture = try ComposerWindow()

      // when
      fixture.window.appearance = NSAppearance(named: appearance)
      try fixture.review()

      // then
      #expect(fixture.surface.buttons.play.effectiveAppearance.name == .darkAqua)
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
      #expect(stack.frame.minX > fixture.surface.bubble.frame.maxX)
      #expect(stack.frame.maxX < fixture.surface.buttons.capture.frame.minX)
    }
  }
#endif
