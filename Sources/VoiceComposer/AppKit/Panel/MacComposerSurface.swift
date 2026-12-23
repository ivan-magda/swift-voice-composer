#if os(macOS)
  import AppKit

  final class ComposerSurface: NSView {
    weak var owner: VoiceComposerView?
    private(set) var state = ComposerState()
    let buttons = ComposerButtons()
    let glow = VoiceGlowView(frame: .zero)
    private let motion = ComposerMotion()
    private let waves = RecordingWaves()
    let field = TranscriptField(usingTextLayoutManager: true)
    private(set) lazy var scroll = TranscriptViewport(field: field)
    let bubble = PanelCard()
    let playback = PanelCard()
    let track = RecordingTrack()
    let time = NSTextField(labelWithString: "")
    let status = NSTextField(wrappingLabelWithString: "")
    let picker = NSSegmentedControl(
      labels: [ComposerLabel.text.title, ComposerLabel.audio.title],
      trackingMode: .selectOne,
      target: nil,
      action: nil
    )

    private var applying = false
    /// False until the panel has been laid out on screen. Nothing moves from an unseen state.
    var presented = false
    /// A control of the panel had focus when it was disabled or hidden.
    var returnsFocus = false
    private var backdropTop: CGFloat = 0

    var launchedButton: ComposerButton? { motion.submission.launched }

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      configurePlayer()
      configureText()
      configureButtons()
      addSubview(motion.departures)
      addSubview(motion.drop)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window == nil {
        motion.stop()
        waves.stop()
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
      let top =
        subviews
        .filter { !$0.isHidden && $0 !== motion.drop && $0 !== motion.departures }
        .map(\.frame.minY).min()
        ?? bounds.maxY
      if backdropTop != top {
        backdropTop = top
        needsDisplay = true
      }

      scroll.followTailIfNeeded()
      presented = window != nil
    }

    func display(_ next: ComposerState) {
      let previous = state
      state = next
      field.theme = next.configuration.theme
      glow.update(next)
      waves.update(
        around: buttons.capture,
        in: self,
        level: next.voice?.loudness ?? 0,
        active: next.stage == .recording
      )
      field.processingSince = glow.sheenEpoch
      field.isListening = next.stage == .recording

      if onlyAudioProgress(previous) {
        updatePlayer()
        return
      }

      applying = true
      defer { applying = false }
      motion.prepare(previous, in: self)
      let hadFocus = containsFocus
      updateControls()
      updateField(previous)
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
      updateFocus(previous)
      announceStatus(previous)
      needsLayout = true
    }
  }

  // MARK: - Setup

  extension ComposerSurface {
    private func configureText() {
      field.prepare()
      field.delegate = self
      field.onOpen = { [weak self] offset in
        self?.owner?.act(.editor(.openEditor(offset)))
      }
      field.onInputChange = { [weak self] in
        self?.acceptInput()
      }
      if #available(macOS 14, *) {
        bubble.clipsToBounds = false
      }
      bubble.layer?.masksToBounds = false
      bubble.addSubview(glow)
      bubble.addSubview(scroll)
      addSubview(bubble)

      status.font = .systemFont(ofSize: 12, weight: .medium)
      status.textColor = .secondaryLabelColor
      status.drawsBackground = false
      status.setAccessibilityIdentifier("voiceComposer.status")
      status.wantsLayer = true
      addSubview(status)
    }

    private func configurePlayer() {
      addSubview(playback)
      track.target = self
      track.action = #selector(seek)
      playback.addSubview(track)
      time.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
      time.alignment = .center
      playback.addSubview(time)
      picker.target = self
      picker.action = #selector(selectFormat)
      picker.segmentStyle = .rounded
      picker.controlSize = .large
      picker.setAccessibilityIdentifier("voiceComposer.format")
      addSubview(picker)
    }

    private func configureButtons() {
      for button in buttons.all where button !== buttons.play {
        addSubview(button)
      }
      // The player is tinted in both appearances, so its controls stay white like the waveform.
      buttons.play.appearance = NSAppearance(named: .darkAqua)
      playback.addSubview(buttons.play)
      buttons.capture.onPress = { [weak self] in
        self?.capture()
      }
      buttons.remove.onPress = { [weak self] in
        self?.owner?.act(.discard)
      }
      buttons.play.onPress = { [weak self] in
        self?.owner?.act(.player(.togglePlayback))
      }
      buttons.submit.onPress = { [weak self] in
        guard let self else {
          return
        }

        motion.submission.source = buttons.submit
        owner?.confirm(state.primaryFormat)
      }
      buttons.submitText.onPress = { [weak self] in
        self?.motion.submission.source = self?.buttons.submitText
        self?.owner?.confirm(.text)
      }
      buttons.undoEnhancement.onPress = { [weak self] in
        self?.owner?.act(.editor(.undoEnhancement))
      }
      buttons.restore.onPress = { [weak self] in
        self?.owner?.act(.editor(.returnToRecording))
      }
      buttons.edit.onPress = { [weak self] in
        self?.owner?.act(.editor(.openEditor(0)))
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
    private func onlyAudioProgress(_ previous: ComposerState) -> Bool {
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
      playback.playerColor = state.configuration.theme.mainColor
      playback.isPlayer = state.showsPlayer
      updatePlayer()
      if !state.showsPicker || state.phase != .reviewing {
        picker.yieldFocus()
      }
      picker.isHidden = !state.showsPicker
      picker.isEnabled = state.phase == .reviewing
      picker.selectedSegment = state.selection == .audio ? 1 : 0
      buttons.update(
        state,
        hasDelegate: owner?.delegate != nil,
        offersEnhancement: owner?.session.offersEnhancement == true
      )

      status.stringValue = state.status?.title ?? ""
      status.isHidden = status.stringValue.isEmpty
      status.textColor = state.notice == nil ? .secondaryLabelColor : .labelColor
    }

    private func updateField(_ previous: ComposerState) {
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
      bubble.isHidden = state.mode == .audioOnly
      let placeholder: ComposerLabel =
        state.configuration.submitAction == .save ? .notePlaceholder : .placeholder
      let prompt: ComposerLabel =
        state.isOpening ? .preparing : recording ? .listening : placeholder
      field.placeholder = prompt.title
      let provisional = state.voice?.recognition.isPending == true
      field.setAccessibilityLabel(provisional ? ComposerLabel.partial.title : placeholder.title)
      field.setAccessibilityHelp(state.canEdit ? ComposerLabel.edit.title : state.status?.title)

      if recording {
        scroll.prepareForWords()
        field.displayTranscript(state.voice?.transcript ?? "", provisional: provisional)
      } else if let suggestion = state.editor.reveal {
        field.displaySuggestion(suggestion) { [weak self] in
          self?.owner?.act(.editor(.revealed(suggestion.id)))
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

  // MARK: - Input

  extension ComposerSurface: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
      acceptInput()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
      if field.string == state.editor.text && field.selectedRange() != state.editor.selection {
        acceptInput()
      }
    }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
      switch command {
      case #selector(NSResponder.insertTab(_:)):
        window?.selectNextKeyView(field)
      case #selector(NSResponder.insertBacktab(_:)):
        window?.selectPreviousKeyView(field)
      default:
        return false
      }
      return true
    }

    private func acceptInput() {
      guard !applying && !state.showsRecorder && field.isEditable else {
        return
      }

      let edit = EditorEvent.edit(
        field.string,
        selection: field.selectedRange(),
        composing: field.hasMarkedText()
      )
      owner?.act(.editor(edit))
    }

    private func capture() {
      switch state.stage {
      case .preparing:
        owner?.act(.capture(.cancelStart))
      case .recording:
        owner?.act(.capture(.pause))
      case .idle, .reviewing:
        owner?.act(.capture(.start))
      default:
        return
      }
    }

    @objc private func seek() {
      owner?.act(.player(.seek(track.doubleValue)))
    }

    @objc private func selectFormat() {
      owner?.act(.select(picker.selectedSegment == 1 ? .audio : .text))
    }
  }
#endif
