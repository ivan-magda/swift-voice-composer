#if canImport(UIKit)
  import Testing
  import UIKit

  @testable import VoiceComposer

  /// What the eye already follows must not vanish while the panel changes.
  @MainActor
  struct PanelContinuityTests {
    @Test func aLongImprovementStartsFromItsFirstLine() {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
      let field = TranscriptField(frame: CGRect(x: 0, y: 0, width: 300, height: 88))
      window.addSubview(field)
      field.showTranscript(String(repeating: "By the station ", count: 60), provisional: false)
      field.layoutIfNeeded()
      field.setContentOffset(CGPoint(x: 0, y: 300), animated: false)
      let improved = String(repeating: "At the station ", count: 60)

      // when
      field.showSuggestion(Suggestion(id: UUID(), text: improved)) {}
      field.layoutIfNeeded()
      // UIKit asks to scroll to the caret of a focused field after the text has changed.
      field.setContentOffset(CGPoint(x: 0, y: 97), animated: false)

      // then
      #expect(field.contentOffset.y == 0)
      withExtendedLifetime(window) {}
    }

    /// The offsets are the ones UIKit asks for when it only has to show the caret.
    @Test func aFocusedLineRestsWholeInsideTheCard() {
      // given
      let field = TranscriptField(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
      field.textContainerInset = UIEdgeInsets(top: 12, left: 15, bottom: 12, right: 15)
      field.text = String(repeating: "By the station ", count: 60)
      field.layoutIfNeeded()
      let end = field.contentSize.height - field.bounds.height

      // when
      let offsets = [120, 11, end - 11, end - 2].map { requested in
        field.setContentOffset(CGPoint(x: 0, y: requested), animated: false)
        return field.contentOffset.y
      }

      // then
      // The last request leaves the edge, as a dragged selection does in small steps.
      #expect(offsets == [120, 0, end, end - 2])
    }

    @Test func fourLinesFitTheCardWithoutScrolling() {
      // given
      let surface = ComposerSurface(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      var state = ComposerState()

      // when
      let lines = "One\nTwo\nThree\nFour"
      let caret = NSRange(location: 0, length: 0)
      state.send(.action(.editor(.edit(lines, selection: caret, composing: false))))
      surface.display(state)
      surface.layoutIfNeeded()

      // then
      #expect(surface.field.contentSize.height <= surface.field.bounds.height)
    }

    @Test func thePanelTravelsWithTheKeyboardAsOnePiece() {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      let surface = ComposerSurface(frame: CGRect(x: 0, y: 0, width: 390, height: 400))
      window.addSubview(surface)
      surface.display(ComposerState())
      surface.layoutIfNeeded()
      let place = surface.actions.capture.frame

      // when
      UIView.animate(withDuration: 0.4) {
        surface.frame.size.height = 700
        surface.layoutIfNeeded()
      }

      // then
      #expect(surface.actions.capture.frame == place.offsetBy(dx: 0, dy: 300))
      #expect(surface.actions.capture.layer.animation(forKey: "position") == nil)
      let travel = surface.layer.animation(forKey: "bounds.origin") as? CABasicAnimation
      #expect((travel?.fromValue as? NSValue)?.cgPointValue.y == 300)
      withExtendedLifetime(window) {}
    }

    @Test func controlsStopWhereTheyAreBeforeTheKeyboardLeaves() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      let surface = ComposerSurface(frame: window.bounds)
      window.addSubview(surface)
      var state = ComposerState()
      _ = try state.review()
      surface.display(state)
      surface.layoutIfNeeded()
      surface.display(ComposerState())
      try #require(surface.movement?.state == .active)

      // when
      surface.dismissKeyboard()

      // then
      #expect(surface.movement == nil)
      withExtendedLifetime(window) {}
    }

    @Test func theWashReachesTheEdgeOfAFloatingSheet() {
      // given
      let window = SafeAreaWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      let sheet = SafeAreaView(frame: CGRect(x: 8, y: 300, width: 374, height: 392))
      let surface = ComposerSurface(frame: CGRect(x: 0, y: 0, width: 374, height: 358))
      window.addSubview(sheet)
      sheet.addSubview(surface)

      // when
      surface.display(ComposerState())
      surface.layoutIfNeeded()

      // then
      #expect(surface.convert(surface.backdrop.frame, to: sheet).maxY == sheet.bounds.maxY)
      withExtendedLifetime(window) {}
    }

    @Test func theWashGrowsTogetherWithTheCard() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      let surface = ComposerSurface(frame: window.bounds)
      window.addSubview(surface)
      var state = ComposerState()
      surface.display(state)
      surface.layoutIfNeeded()
      let height = surface.backdrop.frame.height

      // when
      _ = try state.review()
      surface.display(state)

      // then
      #expect(surface.backdrop.frame.height > height)
      #expect(surface.backdrop.layer.animation(forKey: "bounds.size") != nil)
      withExtendedLifetime(window) {}
    }

    @Test func theInvitationToSpeakDissolvesUnderTheFirstWord() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
      let field = TranscriptField(frame: CGRect(x: 0, y: 0, width: 300, height: 46))
      field.font = .preferredFont(forTextStyle: .body)
      field.placeholder = "Listening…"
      window.addSubview(field)
      field.showTranscript("", provisional: true)
      field.layoutIfNeeded()

      // when
      field.showTranscript("Hello", provisional: true)
      field.layoutIfNeeded()

      // then
      let overlays = (field.layer.superlayer?.sublayers ?? []).flatMap { $0.sublayers ?? [] }
      #expect(overlays.contains { $0.animation(forKey: "dissolve") != nil })
      withExtendedLifetime(window) {}
    }

    @Test func theFinishedTakeKeepsItsSymbolWhileTheNextOnePrepares() throws {
      // given
      let surface = ComposerSurface(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      var state = ComposerState()
      _ = try state.review()
      surface.display(state)

      // when
      state.send(.action(.capture(.start)))
      surface.display(state)

      // then
      #expect(state.stage == .preparing)
      #expect(!surface.actions.play.isHidden)
      #expect(!surface.actions.play.isEnabled)
    }

    @Test func aRecorderWithoutTextRestsAsAFieldBesideItsButton() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      let surface = ComposerSurface(frame: window.bounds)
      window.addSubview(surface)
      var state = ComposerState(mode: .audioOnly)
      surface.display(state)
      surface.layoutIfNeeded()
      let button = surface.actions.capture.frame
      #expect(!surface.bubble.isHidden)

      // when
      state.send(.action(.capture(.start)))
      surface.display(state)
      surface.layoutIfNeeded()
      #expect(!surface.bubble.isHidden)

      let id = try #require(state.pendingStart)
      state.send(.action(.capture(.started(attempt: id, recognition: .disabled))))
      surface.display(state)
      surface.layoutIfNeeded()

      // then
      #expect(surface.bubble.isHidden)
      #expect(!surface.track.isHidden)
      #expect(surface.actions.capture.frame == button)
      withExtendedLifetime(window) {}
    }
  }

  private final class SafeAreaWindow: UIWindow {
    override var safeAreaInsets: UIEdgeInsets {
      UIEdgeInsets(top: 0, left: 0, bottom: 34, right: 0)
    }
  }

  private final class SafeAreaView: UIView {
    override var safeAreaInsets: UIEdgeInsets {
      UIEdgeInsets(top: 0, left: 0, bottom: 34, right: 0)
    }
  }
#endif
