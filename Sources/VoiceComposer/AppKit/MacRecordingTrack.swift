#if os(macOS)
  import AppKit

  /// Using the native slider preserves keyboard seeking and VoiceOver adjustment.
  final class RecordingTrack: NSSlider {
    private let waveform = WaveformCell()
    private var dragging = false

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
      let duration = state.voice?.duration ?? 0
      waveform.levels = state.voice?.levels ?? []
      waveform.reviewing = state.showsPlayer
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

    func disperse(in overlay: NSView, returning: Bool) {
      guard let layer = overlay.layer, bounds.width > 0 else {
        return
      }

      let particles = CALayer()
      particles.frame = overlay.bounds
      layer.addSublayer(particles)

      CATransaction.begin()
      CATransaction.setCompletionBlock {
        particles.removeFromSuperlayer()
      }

      let start = CACurrentMediaTime()
      for (index, bar) in waveform.bars(in: bounds).enumerated() {
        for row in 0..<max(1, Int(bar.height / 3)) {
          let point = NSPoint(x: bar.midX, y: bar.minY + CGFloat(row) * 3)
          let origin = convert(point, to: overlay)
          let angle = CGFloat(index * 31 + row * 7)
          let destination = NSPoint(
            x: origin.x + 18 * sin(angle),
            y: origin.y - 6 - 32 * abs(cos(angle))
          )

          let dot = CALayer()
          dot.frame = NSRect(x: origin.x, y: origin.y, width: 2, height: 2)
          dot.cornerRadius = 1
          dot.opacity = 0
          dot.backgroundColor = NSColor.controlAccentColor.cgColor
          particles.addSublayer(dot)

          let position = CABasicAnimation(keyPath: "position")
          position.fromValue = returning ? destination : origin
          position.toValue = returning ? origin : destination
          let opacity = CABasicAnimation(keyPath: "opacity")
          opacity.fromValue = returning ? 0 : 1
          opacity.toValue = returning ? 1 : 0
          let group = CAAnimationGroup()
          group.animations = [position, opacity]
          group.duration = returning ? 0.23 : 0.36
          group.beginTime = start + (returning ? 0.14 : 0.24) * bar.midX / bounds.width
          group.fillMode = .backwards
          dot.add(group, forKey: "disperse")
        }
      }
      CATransaction.commit()
    }
  }

  private final class WaveformCell: NSSliderCell {
    var levels: [Float] = []
    var reviewing = false

    func bars(in bounds: NSRect) -> [NSRect] {
      let count = max(1, Int((bounds.width - 12) / 4))
      let peaks = Waveform.peaks(levels, columns: count)
      return peaks.enumerated().map { index, peak in
        let height = 3 + 19 * peak
        return NSRect(
          x: 6 + CGFloat(index) * 4,
          y: bounds.midY - height / 2,
          width: 2.5,
          height: height
        )
      }
    }

    override func drawBar(inside rect: NSRect, flipped: Bool) {
      guard let bounds = controlView?.bounds else {
        return
      }

      let fraction = doubleValue / maxValue
      let unplayed = NSColor.controlAccentColor.withAlphaComponent(0.45)
      for bar in bars(in: bounds) {
        let played = bar.midX <= fraction * bounds.width
        let color = reviewing && !played ? unplayed : NSColor.controlAccentColor
        color.setFill()
        NSBezierPath(roundedRect: bar, xRadius: 1.25, yRadius: 1.25).fill()
      }
    }

    override func drawKnob(_ knobRect: NSRect) {
      guard reviewing, let bounds = controlView?.bounds else {
        return
      }

      let thumb = NSRect(x: knobRect.midX - 1.5, y: bounds.midY - 11, width: 3, height: 22)
      NSColor.controlAccentColor.setFill()
      NSBezierPath(roundedRect: thumb, xRadius: 1.5, yRadius: 1.5).fill()
    }
  }
#endif
