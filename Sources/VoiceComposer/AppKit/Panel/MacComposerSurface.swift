#if os(macOS)
  import AppKit

  final class ComposerSurface: NSView {
    weak var owner: VoiceComposerView?
    private(set) var state = ComposerState()
    let buttons = ComposerButtons()
    let glow = VoiceGlowView(frame: .zero)
    private let motion = ComposerMotion()
    private let ripples = RecordingWaves()
    /// The ripples of the button spread over the card, below its other buttons.
    let waves = PanelBackground(frame: .zero)
    let field = TranscriptField(usingTextLayoutManager: true)
    private(set) lazy var scroll = TranscriptViewport(field: field)
    let bubble = PanelCard()
    let playback = PanelGroup()
    let track = RecordingTrack()
    let time = NSTextField(labelWithString: "")
    let status = NSTextField(wrappingLabelWithString: "")
    private let statusSheen = StatusSheen()

    /// True while the panel itself changes the field, so no edit is reported back.
    private(set) var applying = false
    /// False until the panel has been laid out on screen. Nothing moves from an unseen state.
    var presented = false
    /// A control of the panel had focus when it was disabled or hidden.
    var returnsFocus = false
    /// Without text the whole field starts a recording, not only its microphone.
    private let startClick = NSClickGestureRecognizer()
    private var backdropTop: CGFloat = 0

    var launchedButton: ComposerButton? { motion.submission.launched }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      configureText()
      configurePlayer()
      configureStatus()
      configureButtons()
      addSubview(motion.departures)
      addSubview(motion.drop)
      observeAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window == nil {
        motion.stop()
        ripples.stop()
        track.cancelParticles()
      }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      let hit = super.hitTest(point)
      return hit === self ? nil : hit
    }

    override func draw(_ dirtyRect: NSRect) {
      super.draw(dirtyRect)
      let color = NSColor.windowBackgroundColor
      let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

      let gradient = NSGradient(
        starting: color.withAlphaComponent(0),
        ending: color.withAlphaComponent(opaque ? 1 : 0.97)
      )
      // The document may rest right above the bar. Only a card that covers it needs a wash.
      let reserved = bounds.maxY - (owner?.intrinsicContentSize.height ?? 0)
      let rise: CGFloat = backdropTop < reserved ? 50 : 12
      gradient?.draw(
        from: NSPoint(x: 0, y: backdropTop - rise),
        to: NSPoint(x: 0, y: backdropTop),
        options: .drawsAfterEndingLocation
      )
    }

    override func layout() {
      super.layout()
      guard bounds.width > 0, bounds.height > 0 else {
        return
      }

      motion.layout(self)
      updateSheen()
      updateBackdrop()
      scroll.followTailIfNeeded()
      presented = window != nil
    }

    func display(_ next: ComposerState) {
      let previous = state
      state = next
      field.theme = next.configuration.theme

      glow.update(next)
      ripples.update(
        around: buttons.capture,
        in: waves,
        level: next.voice?.loudness ?? 0,
        active: next.stage == .recording
      )

      field.processingSince = glow.sheenEpoch
      field.isListening = next.stage == .recording

      if onlyAudioProgress(from: previous) {
        updatePlayer()
        return
      }

      applying = true
      defer { applying = false }

      motion.prepare(from: previous, in: self)

      let hadFocus = containsFocus
      updateControls()
      updateField(from: previous)

      if hadFocus && !containsFocus {
        returnsFocus = true
      }

      if previous.stage == .recording && state.showsPlayer {
        field.sweepAfterPause()
      }

      if previous.stage == .preparing && previous.voice == nil && state.stage == .recording {
        field.revealAfterRise()
      }

      motion.controlsChanged(from: previous, in: self)

      updateFocus(from: previous)
      announceStatus(from: previous)
      needsLayout = true
    }
  }

  // MARK: - System settings

  extension ComposerSurface {
    private func observeAppearance() {
      NSWorkspace.shared.notificationCenter.addObserver(
        self,
        selector: #selector(refreshLayout),
        name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
        object: nil
      )
    }

    @objc private func refreshLayout() {
      needsLayout = true
    }
  }

  // MARK: - Setup

  extension ComposerSurface {
    private func configureText() {
      field.prepare()
      field.delegate = self

      field.onOpen = { [weak self] offset in
        self?.owner?.act(.editor(.openEditor(offset: offset)))
      }

      field.onInputChange = { [weak self] in
        self?.acceptInput()
      }

      if #available(macOS 14, *) {
        bubble.clipsToBounds = false
      }

      bubble.layer?.masksToBounds = false
      startClick.target = self
      startClick.action = #selector(startRecording)
      bubble.addGestureRecognizer(startClick)
      bubble.addSubview(glow)
      bubble.addSubview(scroll)
      addSubview(bubble)
    }

    private func configureStatus() {
      // The percent grows without moving the words beside it.
      status.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
      status.textColor = .secondaryLabelColor
      status.drawsBackground = false
      status.setAccessibilityIdentifier("voiceComposer.status")
      status.wantsLayer = true
      addSubview(status)
    }

    private func configurePlayer() {
      playback.wantsLayer = true
      addSubview(waves)
      addSubview(playback)
      track.target = self
      track.action = #selector(seek)
      playback.addSubview(track)

      time.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
      time.alignment = .center
      playback.addSubview(time)
    }

    private func configureButtons() {
      for button in buttons.all where button !== buttons.play {
        addSubview(button)
      }

      playback.addSubview(buttons.play)
      buttons.capture.onPress = { [weak self] in
        self?.takeFocus()
        self?.capture()
      }

      buttons.remove.onPress = { [weak self] in
        self?.owner?.act(.discard)
      }

      buttons.play.onPress = { [weak self] in
        self?.owner?.act(.player(.togglePlayback))
      }

      buttons.submitText.onPress = { [weak self] in
        self?.motion.submission.source = self?.buttons.submitText
        self?.owner?.confirm(.text)
      }

      buttons.submitAudio.onPress = { [weak self] in
        self?.motion.submission.source = self?.buttons.submitAudio
        self?.owner?.confirm(.audio)
      }

      buttons.undoEnhancement.onPress = { [weak self] in
        self?.owner?.act(.editor(.undoEnhancement))
      }

      buttons.restore.onPress = { [weak self] in
        self?.owner?.act(.editor(.returnToRecording))
      }

      buttons.edit.onPress = { [weak self] in
        self?.owner?.act(.editor(.openEditor(offset: 0)))
      }

      buttons.enhance.onPress = { [weak self] in
        guard let self else {
          return
        }

        owner?.act(.editor(state.phase == .enhancing ? .cancelEnhancement : .enhance))
      }
    }
  }

  // MARK: - Rendering

  extension ComposerSurface {
    private func updateBackdrop() {
      let controls = subviews.filter { view in
        !view.isHidden && ![motion.drop, motion.departures, waves].contains(view)
      }
      let top = controls.map(\.frame.minY).min() ?? bounds.maxY

      if backdropTop != top {
        backdropTop = top
        needsDisplay = true
      }
    }

    private func onlyAudioProgress(from previous: ComposerState) -> Bool {
      guard previous.phase == state.phase else {
        return false
      }

      let captured = previous.voice?.duration != state.voice?.duration && state.stage == .recording
      let playing = previous.position != state.position && state.isPlaying && previous.isPlaying
      return captured || playing
    }

    private func updatePlayer() {
      track.update(state)
      let duration = state.voice?.duration ?? 0
      let elapsed = Waveform.time(state.position > 0 ? state.position : duration)
      let recording = state.stage == .recording

      if recording {
        let fraction = Int(duration * 100) % 100
        let digits = String(format: "● %@.%02d", elapsed, fraction)
        // One more digit takes room from the waveform.
        needsLayout = needsLayout || digits.count != time.stringValue.count
        time.stringValue = digits
        time.textColor = .systemRed
      } else {
        buttons.play.displayPlayback(state, time: elapsed)
      }

      time.isHidden = !recording
      time.setAccessibilityLabel(recording ? ComposerLabel.recording.title : nil)
      time.setAccessibilityValue(elapsed)
    }

    private func updateControls() {
      let visible = state.showsTrack
      if !visible {
        playback.yieldFocus()
      }

      playback.isHidden = !visible
      track.isHidden = !visible

      updatePlayer()

      buttons.update(
        state,
        hasDelegate: owner?.delegate != nil,
        offersEnhancement: owner?.session.offersEnhancement == true
      )

      status.stringValue = state.statusText ?? ""
      status.isHidden = status.stringValue.isEmpty
      status.textColor = state.notice == nil ? .secondaryLabelColor : .labelColor
    }

    private func updateSheen() {
      guard state.animatesStatus, let layer = status.layer,
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      else {
        statusSheen.stop()
        return
      }

      statusSheen.shine(
        over: status.textBitmap(),
        in: layer,
        light: state.configuration.theme.palette(for: status)
      )
    }

    private func updateField(from previous: ComposerState) {
      if field.hasMarkedText() && !state.editor.isComposing {
        field.unmarkText()
      }

      let recording = state.showsRecorder
      let editable =
        !recording && !state.isOpening && state.submission == nil && state.allowsText
      if field.isEditable != editable {
        field.isEditable = editable
        field.isSelectable = editable
      }

      field.isTranscript = recording
      scroll.isHidden = !state.showsCard
      startClick.isEnabled = state.mode == .audioOnly && state.canStart
      field.setAccessibilityElement(state.mode != .audioOnly)

      field.placeholder = state.prompt.title
      let provisional = state.voice?.recognition.isPending == true
      field.setAccessibilityLabel(
        provisional ? ComposerLabel.partial.title : state.inputLabel.title
      )
      field.setAccessibilityHelp(state.canEdit ? ComposerLabel.edit.title : state.status?.title)

      if recording {
        scroll.prepareForWords()
        field.displayTranscript(state.voice?.transcript ?? "", provisional: provisional)
      } else if let suggestion = state.editor.reveal {
        field.displaySuggestion(suggestion) { [weak self] in
          self?.owner?.act(.editor(.revealed(id: suggestion.id)))
        }
      } else if !field.hasMarkedText() && !state.editor.isComposing {
        field.display(
          state.editor.text,
          selection: state.editor.selection,
          returning: previous.canUndoEnhancement && !state.canUndoEnhancement
        )
      }
    }
  }
#endif
