#if os(macOS)
  import AppKit
  import Testing

  @testable import VoiceComposer

  @MainActor
  struct AppKitMotionTests {
    @Test
    func pausingFromTheKeyboardKeepsFocusOnThePlayer() throws {
      // given
      let fixture = try ComposerWindow()
      let host = NSTextView(usingTextLayoutManager: true)
      fixture.content.addSubview(host)
      let capture = fixture.surface.buttons.capture
      capture.performClick(nil)
      capture.nextKeyView = host
      fixture.window.makeFirstResponder(capture)
      try #require(fixture.window.firstResponder === capture)

      // when
      capture.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(fixture.session.phase == .reviewing)
      #expect(fixture.window.firstResponder === fixture.surface.buttons.play)
    }

    @Test(arguments: [DropFlight.card, .enhancement])
    func aDropLandsOnTheCurrentTargetAfterResizing(flight: DropFlight) {
      // given
      let source = CGRect(x: 308, y: 336, width: 38, height: 36)
      let card = CGRect(x: 12, y: 230, width: 280, height: 64)
      let resized = CGRect(x: 12, y: 180, width: 445, height: 44)

      // when
      let opening = flight.sample(after: 0.05, source: source, target: card)
      let rising = flight.sample(after: 0.2, source: source, target: resized)
      let landing = flight.sample(after: flight.duration, source: source, target: resized)

      // then
      #expect(opening.reveal == 0)
      #expect(rising.rect.midY < opening.rect.midY)
      #expect(rising.rect.width < 36)
      #expect(landing.reveal == 1)
      #expect(landing.rect == resized)
    }

    @Test
    func aDelayedEnhanceButtonArrivesOnlyOnce() throws {
      // given
      let fixture = try ComposerWindow()
      let media = try #require(fixture.session.media as? MediaScript)
      let surface = fixture.surface
      let button = surface.buttons.enhance
      let drop = try #require(surface.subviews.compactMap { $0 as? ComposerDrop }.first)
      media.offersEnhancement = false
      try fixture.review()
      try #require(button.isHidden)

      // when
      media.offersEnhancement = true
      fixture.bar.render()
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(!button.isHidden)
      #expect(drop.isHidden == NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
      drop.stop()

      fixture.bar.render()
      fixture.content.layoutSubtreeIfNeeded()
      #expect(drop.isHidden)

      fixture.session.send(.action(.submit(.text) { _ in }))
      let id = try #require(fixture.session.state.submission)
      fixture.session.send(.submitted(id: id, result: .rejected))
      fixture.content.layoutSubtreeIfNeeded()
      #expect(!button.isHidden)
      #expect(drop.isHidden)
    }

    @Test
    func restoringTheRecordingKeepsEnhanceInPlaceWhileCheckingTheTranscript() throws {
      // given
      let fixture = try ComposerWindow()
      let media = try #require(fixture.session.media as? MediaScript)
      let surface = fixture.surface
      let button = surface.buttons.enhance
      let drop = try #require(surface.subviews.compactMap { $0 as? ComposerDrop }.first)
      media.offersEnhancement = true
      try fixture.review()
      surface.buttons.edit.performClick(nil)
      try #require(!button.isHidden)

      // when
      media.proofreading = DraftProofreading()
      surface.buttons.restore.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()
      #expect(!button.isHidden)
      #expect(!button.isEnabled)

      media.proofreading = nil
      fixture.bar.render()
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(button.isEnabled)
      #expect(!button.isHidden)
      #expect(drop.isHidden)
    }

    @Test
    func theIdleFieldExplainsTheWaitUntilAudioArrives() throws {
      // given
      let surface = try ComposerWindow().surface
      var state = ComposerState()

      // when
      state.stage = .preparing
      surface.display(state)

      // then
      #expect(!surface.scroll.isHidden)
      #expect(surface.field.placeholder == ComposerLabel.preparing.title)
      #expect(!surface.field.isEditable)
    }

    @Test
    func theFieldGrowsIntoTheCardAboveItsLowerEdge() throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      let field = surface.bubble.frame
      // Commits the layers, so an earlier frame is on record when the take starts.
      CATransaction.flush()

      // when
      surface.buttons.capture.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()

      // then
      let card = surface.bubble.frame
      let motion = surface.bubble.layer?.animation(forKey: "composerMove") as? CAAnimationGroup
      let steps = try #require(motion?.animations as? [CABasicAnimation])
      let size = try #require(steps.first { $0.keyPath == "bounds.size" }?.fromValue as? NSSize)
      #expect(size.height == field.height)
      #expect(card.height > field.height)
      #expect(card.maxY == field.maxY)
      #expect(card.contains(surface.playback.frame))
    }

    @Test
    func aBurstOfReadingsScrollsForAsLongAsItsSound() throws {
      // given
      let content = try ComposerWindow().content
      content.wantsLayer = true
      let live = LiveWaveform()
      content.layer?.addSublayer(live.layer)
      live.begin(with: [], duration: 0)
      func receive(_ readings: ClosedRange<Int>, animated: Bool) {
        for reading in readings {
          live.append(0.5, at: Double(reading) / 30)
          live.layout(in: content.bounds, colors: [], animated: animated)
        }
      }

      receive(1...3, animated: false)
      CATransaction.flush()

      // when
      receive(4...6, animated: true)

      // then
      // Three readings cover 0.1 s, one covers 0.033 s. The strip already moves while they arrive,
      // so a slow machine leaves a little less to cover.
      let scroll = try #require(live.layer.firstAnimation(forKey: "scroll"))
      #expect((0.05...0.101).contains(scroll.duration))
    }

    @Test
    func departingControlsNeverTakeAClick() throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      try fixture.review()
      fixture.content.layoutSubtreeIfNeeded()
      let trash = surface.buttons.remove.frame
      let departures = try #require(surface.subviews.compactMap { $0 as? Departures }.first)

      // when
      fixture.session.discard()
      fixture.content.layoutSubtreeIfNeeded()

      // then
      let point = NSPoint(x: trash.midX, y: trash.midY)
      let covering = departures.subviews.contains { $0.frame.contains(point) }
      #expect(covering)
      let hit = surface.hitTest(surface.convert(point, to: surface.superview))
      #expect(hit?.isDescendant(of: departures) != true)
    }

    /// The button stands on the card, so a layer beside the card ends up behind it.
    @Test
    func theAcceptedSymbolFliesOverTheCard() throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      let receiver = Receiver()
      fixture.bar.delegate = receiver
      try fixture.review()
      surface.buttons.submitText.performClick(nil)
      let attempt = try #require(fixture.session.state.submission)

      // when
      fixture.session.send(.submitted(id: attempt, result: .accepted))

      // then
      let flight = surface.layer?.sublayers?.first { $0.animation(forKey: "accepted") != nil }
      let card = try #require(surface.bubble.layer)
      #expect(try #require(flight).zPosition > card.zPosition)
    }

    @Test
    func aPanelThatReturnsDoesNotReplayWhatItMissed() throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      try fixture.review()
      fixture.content.layoutSubtreeIfNeeded()
      let departures = try #require(surface.subviews.compactMap { $0 as? Departures }.first)
      fixture.bar.isHidden = true

      // when
      fixture.session.discard()
      fixture.bar.isHidden = false
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(fixture.session.phase == .idle)
      #expect(surface.superview === fixture.content)
      #expect(departures.subviews.isEmpty)
    }

    @Test
    func earlyPauseAndReturnNeverLeaveTheEditorTransparent() throws {
      // given
      let fixture = try ComposerWindow()
      let surface = fixture.surface
      surface.buttons.capture.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()
      let id = try #require(fixture.session.state.voice?.attempt)

      // when
      fixture.session.pause()
      fixture.session.send(.recognized(attempt: id, update: .final("Room at seven")))
      fixture.session.send(.transcriptVisible(attempt: id))
      surface.buttons.edit.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()
      surface.buttons.restore.performClick(nil)
      fixture.content.layoutSubtreeIfNeeded()

      // then
      #expect(fixture.session.phase == .reviewing)
      #expect(surface.scroll.alphaValue == 1)
      let words = surface.scroll.convert(surface.scroll.bounds, to: surface)
      #expect(words.maxY <= surface.playback.frame.minY)
      #expect(surface.field.string == "Room at seven")
    }

    @Test
    func undoOfEnhancementDoesNotExitTheEditor() throws {
      // given
      let fixture = try ComposerWindow()
      try fixture.review()
      fixture.session.send(.action(.editor(.enhance)))
      let id = try #require(fixture.session.state.editor.request)
      fixture.session.send(.action(.editor(.enhanced(id: id, text: "At 7."))))
      fixture.session.send(.action(.editor(.revealed(id: id))))
      fixture.content.layoutSubtreeIfNeeded()
      let buttons = fixture.surface.buttons
      try #require(!buttons.undoEnhancement.isHidden)
      try #require(!buttons.restore.isHidden)

      // when
      buttons.undoEnhancement.performClick(nil)

      // then
      #expect(fixture.session.phase == .editing)
      #expect(fixture.surface.field.string == "Meet me at seven.")
      #expect(!buttons.restore.isHidden)
      #expect(buttons.undoEnhancement.isHidden)
    }
  }

  extension CALayer {
    fileprivate func firstAnimation(forKey key: String) -> CAAnimation? {
      let children = (sublayers ?? []) + [mask].compactMap { $0 }
      return animation(forKey: key)
        ?? children.lazy.compactMap { $0.firstAnimation(forKey: key) }.first
    }
  }
#endif
