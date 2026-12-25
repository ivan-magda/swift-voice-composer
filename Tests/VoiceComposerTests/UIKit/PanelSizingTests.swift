#if canImport(UIKit)
  import Testing
  import UIKit

  @testable import VoiceComposer

  /// The host decides on the text size, the width and its own controls.
  @MainActor
  struct PanelSizingTests {
    @Test(arguments: [2.0, 754, 3723])
    func thePlaySymbolNeverTouchesTheDigits(duration: TimeInterval) throws {
      // given
      let surface = makeSurface(width: 390)
      let digitFont = UIFont.monospacedDigitSystemFont(ofSize: 19, weight: .medium)
      surface.track.clock.adjustsFontForContentSizeCategory = false
      surface.track.clock.font = digitFont
      var state = ComposerState()
      _ = try state.review()
      state.voice?.duration = duration

      // when
      surface.display(state)
      surface.layoutIfNeeded()

      // then
      let digits = surface.track.clock.frame.offsetBy(dx: surface.track.frame.minX, dy: 0)
      let symbol = surface.actions.play.frame.midX + 7
      #expect(symbol < digits.minX)
    }

    @available(iOS 17, *)
    @Test func aNewTextSizeMakesRoomInTheFinishedWaveform() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      let surface = makeSurface(width: 390)
      window.addSubview(surface)
      surface.traitOverrides.preferredContentSizeCategory = .large
      var state = ComposerState()
      _ = try state.review()
      state.voice?.levels = Array(repeating: 0.5, count: 40)
      surface.display(state)
      surface.layoutIfNeeded()

      // when
      surface.traitOverrides.preferredContentSizeCategory = .accessibilityLarge
      surface.updateTraitsIfNeeded()
      surface.layoutIfNeeded()

      // then
      let track = surface.track
      let bars = try #require(track.waveform.path).boundingBoxOfPath
      let action = surface.actions.submitAudio.frame.offsetBy(dx: -track.frame.minX, dy: 0)
      #expect(bars.minX >= track.clock.frame.maxX)
      #expect(bars.maxX <= action.minX)
    }

    @Test(arguments: [(320.0, false), (402, true)])
    func titlesGiveWayToTheWaveform(width: CGFloat, fits: Bool) throws {
      // given
      let surface = makeSurface(width: width)
      var state = ComposerState()
      state.configuration.submitButtonStyle = .titleAndIcon
      _ = try state.review()

      // when
      surface.display(state)
      surface.layoutIfNeeded()

      // then
      let buttons = [surface.actions.submitText, surface.actions.submitAudio]
      #expect(buttons.allSatisfy { ($0.configuration?.title != nil) == fits })
    }

    /// Right-to-left words start at the edge where the button stands.
    @Test func thePromptOfASilentTakeLeavesRoomForTheButton() throws {
      // given
      let surface = makeSurface(width: 390)
      var state = ComposerState()
      let id = try state.record()
      state.stop(attempt: id)
      state.readyAudio(attempt: id)
      state.send(.recognized(attempt: id, update: .final("")))

      // when
      surface.display(state)
      surface.layoutIfNeeded()

      // then
      let button = surface.actions.submitText
      let prompt = surface.placeholder.convert(surface.placeholder.bounds, to: surface)
      #expect(!surface.placeholder.isHidden)
      #expect(!button.isHidden)
      #expect(prompt.maxX <= button.frame.minX)
    }

    /// Losing the titles in the middle of a take would wrap the words again.
    @Test func titlesDoNotDependOnTheElapsedTime() throws {
      // given
      let surface = makeSurface(width: 375)
      var state = ComposerState()
      state.configuration.submitButtonStyle = .titleAndIcon
      state.configuration.maximumRecordingDuration = 900
      _ = try state.record()

      // when
      let columns = [599.0, 601].map { duration in
        state.voice?.duration = duration
        surface.display(state)
        surface.setNeedsLayout()
        surface.layoutIfNeeded()
        return surface.field.textContainer.size.width
      }

      // then
      #expect(columns[0] == columns[1])
    }

    @Test func aWideAccessoryKeepsItsContentWidth() {
      // given
      let panel = VoiceComposerView(overlayContainer: UIView())
      let surface = makeSurface(width: 390)
      surface.owner = panel
      let buttons = (0..<2).map { _ in
        let button = UIView()
        button.widthAnchor.constraint(equalToConstant: 44).isActive = true
        return button
      }

      let stack = UIStackView(arrangedSubviews: buttons)
      panel.leadingView = stack
      surface.addSubview(stack)

      // when
      surface.display(ComposerState())
      surface.layoutIfNeeded()
      surface.setNeedsLayout()
      surface.layoutIfNeeded()

      // then
      #expect(stack.frame.width == 88)
      #expect(stack.frame.maxX < surface.bubble.frame.minX)
    }

    @available(iOS 17, *)
    @Test(arguments: [240.0, 320, 390])
    func secondaryActionsStayInsideANarrowPanel(width: CGFloat) {
      // given
      let surface = makeSurface(width: width)
      surface.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
      let actions = surface.actions
      let tools = [actions.enhance, actions.restore, actions.undoEnhancement, actions.review]
      surface.display(ComposerState())
      for tool in tools {
        tool.configuration = .plain()
        tool.configuration?.title = "Проверить текст"
        tool.isHidden = false
      }

      // when
      surface.setNeedsLayout()
      surface.layoutIfNeeded()

      // then
      for (index, tool) in tools.enumerated() {
        #expect(tool.frame.width >= 44)
        #expect(tool.frame.maxX <= width)
        #expect(!tools[..<index].contains { $0.frame.intersects(tool.frame) })
      }
    }
  }

  // MARK: - Surface

  extension PanelSizingTests {
    private func makeSurface(width: CGFloat) -> ComposerSurface {
      ComposerSurface(frame: CGRect(x: 0, y: 0, width: width, height: 700))
    }
  }
#endif
