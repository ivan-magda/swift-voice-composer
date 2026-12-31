#if canImport(UIKit)
  import Testing
  import UIKit

  @testable import VoiceComposer

  @MainActor
  struct ComposerSurfaceTests {
    @Test func markedTextPreservesTheRecordingUntilCommit() throws {
      // given
      let fixture = try PanelFixture()
      let session = fixture.session
      let surface = fixture.surface
      session.send(.action(.capture(.start)))
      let id = try #require(session.state.voice?.attempt)
      session.pause()
      session.send(.recognized(attempt: id, update: .final("At seven.")))
      session.send(.transcriptVisible(attempt: id))
      session.send(.action(.editor(.openEditor(offset: 3))))
      defer { withExtendedLifetime(fixture) {} }

      // when
      surface.field.setMarkedText("午", selectedRange: NSRange(location: 1, length: 0))

      // then
      #expect(session.state.canReturn)
      #expect(!session.state.canSubmit(.text))
      surface.field.unmarkText()
      #expect(!session.state.canReturn)
      #expect(session.state.canSubmit(.text))
    }

    @Test(arguments: [
      SubmissionMode.textAndAudio(primary: .text),
      .textAndAudio(primary: .audio),
      .textOnly,
      .audioOnly,
    ])
    func pauseLocationDoesNotBecomeConfirmation(mode: SubmissionMode) throws {
      // given
      let fixture = try PanelFixture()
      let panel = fixture.panel
      panel.configuration.submissionMode = mode
      let surface = fixture.surface
      fixture.session.send(.action(.capture(.start)))
      surface.layoutIfNeeded()
      let point = surface.actions.capture.center

      // when
      fixture.session.pause()
      surface.layoutIfNeeded()

      // then
      for button in [surface.actions.submitText, surface.actions.submitAudio] {
        #expect(button.isHidden || !button.frame.contains(point))
      }
    }

    @Test func recordingDigitsLeaveWithThePauseAndReturnWithTheNextTake() throws {
      // given
      let fixture = try PanelFixture()
      let track = fixture.surface.track
      fixture.session.send(.action(.capture(.start)))
      let first = try #require(fixture.session.state.voice?.attempt)
      fixture.session.send(.action(.capture(.progress(attempt: first, duration: 0.5, level: 0.6))))
      let recording = [track.elapsed, track.recordingLight].map(\.layer.opacity)

      // when
      fixture.session.pause()
      let paused = [track.elapsed, track.recordingLight].map(\.layer.opacity)
      fixture.session.discard()
      fixture.session.send(.action(.capture(.start)))
      let second = try #require(fixture.session.state.voice?.attempt)
      fixture.session.send(.action(.capture(.progress(attempt: second, duration: 0.1, level: 0.6))))
      let resumed = [track.elapsed, track.recordingLight].map(\.layer.opacity)

      // then
      #expect(recording == [1, 1])
      #expect(paused == [0, 0])
      #expect(resumed == [1, 1])
    }

    @Test func discardingMarkedTextCannotResurrectTheDraft() throws {
      // given
      let fixture = try PanelFixture()
      let field = fixture.surface.field
      fixture.panel.text = "Before"
      field.setMarkedText("午", selectedRange: NSRange(location: 1, length: 0))

      // when
      fixture.session.discard()
      field.unmarkText()

      // then
      #expect(field.text == "")
      #expect(!fixture.session.hasDraft)
    }

    @Test func switchingToAudioOnlyReleasesUncommittedInput() throws {
      // given
      let fixture = try PanelFixture()
      let field = fixture.surface.field
      field.setMarkedText("午", selectedRange: NSRange(location: 1, length: 0))

      // when
      fixture.panel.configuration.submissionMode = .audioOnly

      // then
      #expect(field.markedTextRange == nil)
      #expect(fixture.session.state.canStart)
    }

    @Test func hidingAnEditorRelinquishesFirstResponder() throws {
      // given
      let fixture = try PanelFixture()
      let field = fixture.surface.field
      try #require(field.becomeFirstResponder())

      // when
      fixture.panel.isHidden = true

      // then
      #expect(!field.isFirstResponder)
      #expect(fixture.session.observer == nil)
    }

    @Test func confirmationPreservesEditorColumnAndHiddenAccessory() throws {
      // given
      let fixture = try PanelFixture()
      let panel = fixture.panel
      panel.leadingView = UIButton()
      let surface = fixture.surface
      var state = ComposerState()
      _ = try state.review()
      state.send(.action(.editor(.openEditor(offset: 0))))
      surface.display(state)
      surface.layoutIfNeeded()
      let originalWidth = surface.field.bounds.width

      // when
      _ = state.confirm(.text)
      surface.display(state)
      surface.layoutIfNeeded()

      // then
      #expect(panel.leadingView?.isHidden == true)
      #expect(surface.field.bounds.width == originalWidth)
    }

    @Test func localUndoKeepsTheSessionInSync() throws {
      // given
      let fixture = try PanelFixture()
      let field = fixture.surface.field
      try #require(field.becomeFirstResponder())
      field.insertText("First draft")
      let canUndo = field.undoManager?.canUndo == true
      try #require(canUndo)

      // when
      field.undoManager?.undo()

      // then
      #expect(field.text == "")
      #expect(fixture.panel.text == "")
    }

    @Test func replacementCannotUndoIntoThePreviousDraft() throws {
      // given
      let fixture = try PanelFixture()
      let field = fixture.surface.field
      try #require(field.becomeFirstResponder())
      field.insertText("First draft")

      // when
      fixture.panel.text = "Next"
      field.undoManager?.undo()

      // then
      #expect(field.text == "Next")
      #expect(fixture.panel.text == "Next")
    }

    @Test(.timeLimit(.minutes(1)))
    func theFieldItselfReportsTheLastVisibleWord() async throws {
      // given
      let fixture = try PanelFixture()
      let session = fixture.session
      session.send(.action(.capture(.start)))
      let id = try #require(session.state.voice?.attempt)
      session.pause()

      // when
      session.send(.recognized(attempt: id, update: .final("At seven.")))
      let hiddenWordsWereSendable = session.state.canSubmit(.text)

      // then
      #expect(!hiddenWordsWereSendable)
      while !session.state.canSubmit(.text) {
        try await Task.sleep(for: .milliseconds(10))
      }

      #expect(session.state.canEdit)
      withExtendedLifetime(fixture) {}
    }

    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func theSymbolTakesOffOnlyAfterAcceptance(accepts: Bool) async throws {
      // given
      let fixture = try PanelFixture()
      let session = fixture.session
      let surface = fixture.surface
      let feedback = surface.submission
      let (decision, app) = AsyncStream.makeStream(of: Void.self)
      session.send(.action(.editor(.edit("Seven", selection: NSRange(), composing: false))))
      surface.layoutIfNeeded()

      // when
      feedback.source = surface.actions.submitText
      session.send(
        .action(
          .submit(.text) { _ in
            for await _ in decision {}
            if !accepts {
              throw VoiceComposerError.exportFailed
            }
          }
        )
      )

      #expect(feedback.rim?.superlayer === surface.actions.submitText.layer)
      #expect(feedback.flight == nil)

      fixture.panel.isHidden = true
      #expect(feedback.rim == nil)
      fixture.panel.isHidden = false
      #expect(feedback.rim != nil)
      surface.layoutIfNeeded()

      app.finish()
      while session.phase == .submitting {
        try await Task.sleep(for: .milliseconds(10))
      }

      // then
      #expect(feedback.rim == nil)
      #expect((feedback.flight != nil) == accepts)
      withExtendedLifetime(fixture) {}
    }

    @Test(arguments: [true, false])
    func sendingKeepsTheKeyboardForTheNextMessage(accepts: Bool) throws {
      // given
      let fixture = try PanelFixture()
      let session = fixture.session
      let field = fixture.surface.field
      fixture.window.isHidden = false
      try #require(field.becomeFirstResponder())
      field.insertText("Hello")

      // when
      session.send(.action(.submit(.text) { _ in try await Task.sleep(for: .seconds(60)) }))
      let attempt = try #require(session.state.submission)
      // UIKit lowers the keyboard for a field that stops taking touches, then raises it again.
      #expect(field.isUserInteractionEnabled)
      field.insertText(" again")
      #expect(session.state.editor.text == "Hello")
      session.send(.submitted(id: attempt, result: accepts ? .accepted : .rejected))

      // then
      #expect(field.isFirstResponder)
      #expect(field.text == (accepts ? "" : "Hello"))
      withExtendedLifetime(fixture) {}
    }

    @Test(arguments: [SubmitButtonStyle.iconOnly, .titleAndIcon])
    func longTranscriptKeepsOneColumnThroughPauseAndEdit(style: SubmitButtonStyle) throws {
      // given
      let panel = VoiceComposerView(overlayContainer: UIView())
      let surface = ComposerSurface(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
      surface.owner = panel
      var state = ComposerState()
      state.configuration.submitButtonStyle = style
      let id = try state.record()
      let words = String(repeating: "By the station ", count: 35)
      state.send(.recognized(attempt: id, update: .partial(words)))
      surface.display(state)
      surface.layoutIfNeeded()
      let width = surface.field.textContainer.size.width

      // when
      state.stop(attempt: id)
      surface.display(state)
      surface.layoutIfNeeded()
      #expect(surface.field.textContainer.size.width == width)

      state.readyAudio(attempt: id)
      state.send(.recognized(attempt: id, update: .final(words)))
      state.send(.transcriptVisible(attempt: id))
      state.send(.action(.editor(.openEditor(offset: 3))))
      surface.display(state)
      surface.layoutIfNeeded()

      // then
      #expect(surface.field.textContainer.size.width == width)
      #expect(surface.field.text == words)
      #expect(surface.field.selectedRange.location == 3)
      #expect(surface.field.contentSize.height > surface.field.bounds.height)
    }
  }

  // MARK: - Proofreading

  extension ComposerSurfaceTests {
    @Test func aLanguageCheckKeepsAnExistingButtonInPlaceWithoutAcceptingTaps() throws {
      // given
      let fixture = try PanelFixture()
      let button = fixture.surface.actions.enhance
      fixture.media.offersEnhancement = true
      fixture.panel.text = "Please send me the document."
      try #require(!button.isHidden)

      // when
      fixture.media.proofreading = DraftProofreading()
      fixture.panel.text = "Please send me the document tomorrow."
      fixture.session.send(.action(.editor(.enhance)))

      // then
      #expect(!button.isHidden)
      #expect(!button.isUserInteractionEnabled)
      #expect(button.accessibilityTraits.contains(.notEnabled))
      #expect(fixture.session.phase == .editing)
      #expect(fixture.session.state.canSubmit(.text))
    }

    @Test(.timeLimit(.minutes(1)))
    func aRejectedDeliveryDoesNotReplayTheEnhancementEntrance() async throws {
      // given
      let fixture = try PanelFixture()
      let session = fixture.session
      let surface = fixture.surface
      fixture.media.offersEnhancement = true
      session.send(.action(.capture(.start)))
      let id = try #require(session.state.voice?.attempt)
      session.pause()
      session.send(.recognized(attempt: id, update: .final("At seven.")))
      session.send(.transcriptVisible(attempt: id))
      surface.drop.stop()

      // when
      session.send(.action(.submit(.text) { _ in throw VoiceComposerError.exportFailed }))
      while session.phase == .submitting {
        try await Task.sleep(for: .milliseconds(10))
      }

      // then
      #expect(session.state.notice == .rejected)
      #expect(!surface.actions.enhance.isHidden)
      #expect(surface.actions.enhance.alpha == 1)
      withExtendedLifetime(fixture) {}
    }
  }

  // MARK: - Fixtures

  @MainActor
  struct PanelFixture {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 660))
    let media = MediaScript()
    let session: VoiceComposerSession
    let panel: VoiceComposerView
    let surface: ComposerSurface

    init() throws {
      session = VoiceComposerSession(media: media)
      let container = UIView(frame: window.bounds)
      panel = VoiceComposerView(overlayContainer: container, session: session)
      panel.frame = CGRect(x: 0, y: 600, width: 390, height: 60)
      container.addSubview(panel)
      window.addSubview(container)
      window.layoutIfNeeded()
      surface = try #require(container.subviews.compactMap { $0 as? ComposerSurface }.first)
    }
  }
#endif
