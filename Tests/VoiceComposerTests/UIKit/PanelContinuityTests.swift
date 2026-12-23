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
      let offsets = [11, 120, end - 11].map { requested in
        field.setContentOffset(CGPoint(x: 0, y: requested), animated: false)
        return field.contentOffset.y
      }

      // then
      #expect(offsets == [0, 120, end])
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

    @Test func theWideRecordButtonDoesNotTravelAcrossThePanel() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
      let surface = ComposerSurface(frame: window.bounds)
      window.addSubview(surface)
      var state = ComposerState()
      state.configuration.submissionMode = .audioOnly
      surface.display(state)
      surface.layoutIfNeeded()
      let row = surface.actions.capture.frame

      // when
      state.send(.action(.capture(.start)))
      surface.display(state)

      // then
      let button = surface.actions.capture
      #expect(button.frame.width < row.width)
      #expect(button.frame.maxX == row.maxX)
      #expect(button.layer.animation(forKey: "position") == nil)
      withExtendedLifetime(window) {}
    }
  }
#endif
