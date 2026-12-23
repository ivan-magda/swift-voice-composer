#if os(macOS)
  import AppKit

  /// Using the native slider preserves keyboard seeking and VoiceOver adjustment.
  final class RecordingTrack: NSSlider {
    private let waveform = WaveformCell()
    private let live = LiveWaveform(scale: 0.8)
    private var recording = false
    private var theme = VoiceComposerTheme.accent
    private var dragging = false
    private let dust = WaveformParticles()
    private let clock = ComposerDisplayLink()
    private var levels: [Float] = []
    private var previousHeights: [CGFloat] = []
    private var targetHeights: [CGFloat] = []
    private var started: CFTimeInterval = 0
    private var duration: TimeInterval = 0

    override init(frame: NSRect) {
      super.init(frame: frame)
      cell = waveform
      isContinuous = false
      setAccessibilityIdentifier("voiceComposer.track")
      setAccessibilityLabel(ComposerLabel.seek.title)
      wantsLayer = true
      layer?.addSublayer(live.layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func mouseDown(with event: NSEvent) {
      dragging = true
      defer { dragging = false }
      super.mouseDown(with: event)
    }

    func update(_ state: ComposerState) {
      dust.update(state)

      let duration = state.voice?.duration ?? 0
      let samples = state.voice?.levels ?? []
      let changedMode = waveform.reviewing != state.showsPlayer

      theme = state.configuration.theme
      waveform.tint = theme.mainColor
      updateLive(state, samples: samples, duration: duration)

      if changedMode || levels.count != samples.count {
        levels = samples
        waveform.reviewing = state.showsPlayer
        animateLevels(duration: changedMode ? 0.32 : 0.10)
      }

      maxValue = max(0.001, duration)
      if !dragging {
        doubleValue = state.position
      }

      if !state.offersPlayback {
        yieldFocus()
      }

      isEnabled = state.offersPlayback

      setAccessibilityRole(.slider)
      setAccessibilityElement(state.showsPlayer)
      setAccessibilityValueDescription(Waveform.time(state.position))

      needsDisplay = true
    }

    override func layout() {
      super.layout()
      layoutLive()
    }

    override func setFrameSize(_ newSize: NSSize) {
      super.setFrameSize(newSize)
      if newSize.width > 0, columns != targetHeights.count {
        animateLevels(duration: 0)
      }
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window == nil {
        clock.stop()
      }
    }

    /// On the pale card the player would fall apart unseen, so it leaves in the light of the
    /// theme. The symbol and the digits stand where the play button shows them.
    func draw(in rect: NSRect, over play: ComposerButton, ignited: Bool) {
      if ignited {
        fillWithLight(rect)
      }

      NSGraphicsContext.saveGraphicsState()
      let place = NSAffineTransform()
      place.translateX(by: frame.minX, yBy: frame.minY)
      place.concat()
      waveform.drawBars(in: bounds, color: ignited ? .white : nil)
      NSGraphicsContext.restoreGraphicsState()

      guard let cell = play.cell as? NSButtonCell else {
        return
      }

      // Playback stops before the player leaves.
      let ink: NSColor = ignited ? .white : .labelColor
      let symbol = ComposerButton.playbackSymbol("play.fill", color: ink)
      symbol?.draw(in: cell.imageRect(forBounds: play.frame))

      let digits = NSAttributedString(
        string: play.title,
        attributes: [.font: ComposerButton.playbackFont, .foregroundColor: ink]
      )
      let title = cell.titleRect(forBounds: play.frame)
      digits.draw(at: NSPoint(x: title.minX, y: title.midY - digits.size().height / 2))
    }

    private func fillWithLight(_ rect: NSRect) {
      let palette = theme.palette(for: self)
      let colors = (0...6).compactMap { NSColor(cgColor: palette.bar(at: CGFloat($0) / 6)) }
      let capsule = NSBezierPath(
        roundedRect: rect,
        xRadius: rect.height / 2,
        yRadius: rect.height / 2
      )
      NSGradient(colors: colors)?.draw(in: capsule, angle: 0)
    }

    func disperse(in overlay: ComposerSurface, returning: Bool) {
      dust.move(in: overlay, returning: returning)
    }

    func reanchor(in overlay: ComposerSurface) {
      dust.reanchor(in: overlay)
    }

    func cancelParticles() {
      dust.cancel()
    }
  }

  // MARK: - Live meter

  extension RecordingTrack {
    private var columns: Int {
      max(1, Int((bounds.width - 12) / 3.5))
    }

    private func updateLive(_ state: ComposerState, samples: [Float], duration: TimeInterval) {
      let records = state.stage == .recording
      if records && !recording {
        live.begin(with: samples, duration: duration)
      } else if records, let level = samples.last {
        live.append(level, at: duration)
      }

      recording = records
      live.layer.isHidden = state.showsPlayer
      needsLayout = true
    }

    private func layoutLive() {
      guard recording else {
        return
      }

      let palette = theme.palette(for: self)
      live.layout(
        in: bounds,
        colors: (0...6).map { palette.bar(at: CGFloat($0) / 6) },
        animated: window?.isVisible == true
          && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      )
    }

    private func animateLevels(duration: TimeInterval) {
      previousHeights = waveform.heights
      targetHeights = waveform.reviewing ? Waveform.peaks(of: levels, columns: columns) : []

      guard window?.isVisible == true, duration > 0,
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
        previousHeights.count == targetHeights.count
      else {
        clock.stop()
        waveform.heights = targetHeights
        needsDisplay = true
        return
      }

      started = CACurrentMediaTime()
      self.duration = duration

      clock.start(in: self, framesPerSecond: 120) { [weak self] now in
        self?.sample(at: now)
      }
    }

    private func sample(at now: CFTimeInterval) {
      let fraction = min(1, max(0, (now - started) / duration))
      let progress = 1 - pow(1 - fraction, 3)

      waveform.heights = zip(previousHeights, targetHeights).map { start, end in
        start + (end - start) * progress
      }

      needsDisplay = true

      if fraction == 1 {
        clock.stop()
      }
    }
  }

  private final class WaveformCell: NSSliderCell {
    var heights: [CGFloat] = []
    var reviewing = false
    var tint = NSColor.controlAccentColor

    func bars(in bounds: NSRect) -> [NSRect] {
      heights.enumerated().map { index, peak in
        let height = 2.25 + 16 * peak
        return NSRect(
          x: 6 + CGFloat(index) * 3.5,
          y: bounds.midY - height / 2,
          width: 2.25,
          height: height
        )
      }
    }

    override func drawBar(inside rect: NSRect, flipped: Bool) {
      if let bounds = controlView?.bounds {
        drawBars(in: bounds, color: nil)
      }
    }

    /// Without a color the bars show how much has been played.
    func drawBars(in bounds: NSRect, color: NSColor?) {
      let fraction = doubleValue / maxValue
      let unplayed = NSColor.labelColor.withAlphaComponent(0.3)

      for bar in bars(in: bounds) {
        let played = bar.midX <= fraction * bounds.width
        (color ?? (played ? tint : unplayed)).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
      }
    }

    override func drawKnob(_ knobRect: NSRect) {
      // An untouched recording needs no mark at its start.
      guard reviewing, doubleValue > minValue, let bounds = controlView?.bounds else {
        return
      }

      let thumb = NSRect(x: knobRect.midX - 1, y: bounds.midY - 9, width: 2, height: 18)

      tint.setFill()
      NSBezierPath(roundedRect: thumb, xRadius: 1.5, yRadius: 1.5).fill()
    }
  }
#endif
