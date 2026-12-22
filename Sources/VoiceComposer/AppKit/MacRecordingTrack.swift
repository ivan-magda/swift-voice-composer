#if os(macOS)
  import AppKit

  /// Using the native slider preserves keyboard seeking and VoiceOver adjustment.
  final class RecordingTrack: NSSlider {
    private let waveform = WaveformCell()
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
      if changedMode || levels.count != samples.count {
        levels = samples
        waveform.reviewing = state.showsPlayer
        waveform.theme = state.configuration.theme
        animateLevels(duration: changedMode ? 0.32 : 0.10)
      }
      maxValue = max(0.001, duration)
      if !dragging {
        doubleValue = state.position
      }

      // Seeking restarts playback. Disabling the slider in that interval drops focus.
      if case .starting = state.playback {
        isEnabled = true
      } else {
        isEnabled = state.canPlay
      }
      setAccessibilityRole(.slider)
      setAccessibilityElement(state.showsPlayer)
      setAccessibilityValueDescription(Waveform.time(state.position))
      needsDisplay = true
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

    private func animateLevels(duration: TimeInterval) {
      previousHeights = waveform.heights
      if waveform.reviewing {
        targetHeights = Waveform.peaks(levels, columns: columns)
      } else {
        // New samples enter at the right edge. Don't stretch a growing recording
        // across the entire timeline until it is actually ready for seeking.
        let recent = levels.suffix(columns)
        let padding = Array(repeating: CGFloat.zero, count: columns - recent.count)
        targetHeights = padding + recent.map { CGFloat($0) }
      }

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
        self?.sample(now)
      }
    }

    private func sample(_ now: CFTimeInterval) {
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
    var theme = VoiceComposerTheme.accent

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
      guard let bounds = controlView?.bounds else {
        return
      }

      let fraction = doubleValue / maxValue
      let palette = reviewing ? nil : controlView.map { theme.palette(for: $0) }
      let unplayed = NSColor.white.withAlphaComponent(0.52)
      for bar in bars(in: bounds) {
        // The center badge has a translucent native bezel. Keep the waveform
        // clear of its play icon and digits, especially over long silence.
        if reviewing && abs(bar.midX - bounds.midX) < 36 {
          continue
        }

        let played = bar.midX <= fraction * bounds.width
        let color: NSColor = played ? .white : unplayed
        let live = palette.flatMap { NSColor(cgColor: $0.bar(at: bar.midX / bounds.width)) }
        (live ?? color).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
      }
    }

    override func drawKnob(_ knobRect: NSRect) {
      guard reviewing, let bounds = controlView?.bounds else {
        return
      }

      let behindBadge = abs(knobRect.midX - bounds.midX) < 36
      let thumb = NSRect(
        x: knobRect.midX - 1.5,
        y: behindBadge ? bounds.midY + 9 : bounds.midY - 11,
        width: 3,
        height: behindBadge ? 3 : 22
      )
      NSColor.white.setFill()
      NSBezierPath(roundedRect: thumb, xRadius: 1.5, yRadius: 1.5).fill()
    }
  }
#endif
