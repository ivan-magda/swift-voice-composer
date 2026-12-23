#if os(macOS)
  import AppKit

  /// The pause bars become the two sides of the microphone. The rest of the outline
  /// grows from their ends so the action is recognizable throughout the transition.
  final class CaptureGlyph: NSView {
    private let clock = ComposerDisplayLink()
    private var progress: CGFloat = 0
    private var goal: CGFloat?
    private var available = true

    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
      super.init(frame: frame)
      isHidden = true
      setAccessibilityElement(false)
      autoresizingMask = [.width, .height]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      nil
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      if window == nil {
        clock.stop()
        progress = goal ?? 0
      }
    }

    /// The same strokes at rest, for a button that is leaving.
    func still() -> CaptureGlyph {
      let copy = CaptureGlyph(frame: frame)
      copy.progress = progress
      copy.goal = goal
      copy.available = available
      copy.isHidden = isHidden
      return copy
    }

    func update(_ state: ComposerState) {
      let microphone = state.captureOffer == .resume
      available = state.canCapture
      needsDisplay = true
      isHidden = !microphone && state.captureOffer != .pause

      if isHidden {
        clock.stop()
        if state.voice == nil {
          goal = nil
        }

        return
      }

      turn(to: microphone ? 1 : 0)
    }

    override func draw(_ dirtyRect: NSRect) {
      let shape = ramp(from: 0, to: 1)
      let center = NSPoint(x: bounds.midX - 1.8 * shape, y: bounds.midY - 2.2 * shape)
      let color: NSColor = goal == 0 ? .white : .controlTextColor
      (available ? color : .disabledControlTextColor).setStroke()

      for direction: CGFloat in [-1, 1] {
        drawBar(at: center, side: direction, shape: shape)
      }

      drawStand(at: center)
      drawPlus(at: center)
    }
  }

  // MARK: - Turn

  extension CaptureGlyph {
    private func turn(to target: CGFloat) {
      guard goal != target || (!clock.isRunning && progress != target) else {
        return
      }

      let previous = goal
      goal = target
      clock.stop()

      guard previous != nil, window != nil,
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      else {
        progress = target
        return
      }

      let start = CACurrentMediaTime()
      let initial = progress
      let duration = 0.45 * max(0.25, abs(initial - target))

      clock.start(in: self, framesPerSecond: 120) { [weak self] now in
        guard let self else {
          return
        }

        let time = min(1, max(0, (now - start) / duration))
        progress = initial + (target - initial) * time
        needsDisplay = true

        if time == 1 {
          clock.stop()
        }
      }
    }
  }

  // MARK: - Strokes

  extension CaptureGlyph {
    private func ramp(from start: CGFloat, to end: CGFloat) -> CGFloat {
      let value = max(0, min(1, (progress - start) / (end - start)))
      return value * value * (3 - 2 * value)
    }

    private func drawBar(at center: NSPoint, side: CGFloat, shape: CGFloat) {
      let radius = 3.6 - 0.6 * shape
      let halfHeight = 4.6 - 2.3 * shape
      let inset = (1 - ramp(from: 0.1, to: 0.77)) * radius
      let outer = center.x + side * radius
      let top = center.y - halfHeight
      let base = center.y + halfHeight
      let curve = radius - inset

      let path = NSBezierPath()
      path.lineWidth = 3.9 - 2.4 * ramp(from: 0, to: 0.7)
      path.lineCapStyle = .round

      path.move(to: NSPoint(x: center.x + side * inset, y: top - curve))
      path.curve(
        to: NSPoint(x: outer, y: top),
        controlPoint1: NSPoint(x: outer - side * 0.45 * curve, y: top - curve),
        controlPoint2: NSPoint(x: outer, y: top - 0.55 * curve)
      )
      path.line(to: NSPoint(x: outer, y: base))
      path.curve(
        to: NSPoint(x: center.x + side * inset, y: base + curve),
        controlPoint1: NSPoint(x: outer, y: base + 0.55 * curve),
        controlPoint2: NSPoint(x: outer - side * 0.45 * curve, y: base + curve)
      )

      path.stroke()
    }

    private func drawStand(at center: NSPoint) {
      let arm = ramp(from: 0.30, to: 0.9)
      guard arm > 0 else {
        return
      }

      let stand = NSPoint(x: center.x, y: center.y + 2.2)
      let path = NSBezierPath()
      path.lineWidth = 1.5
      path.lineCapStyle = .round

      path.appendArc(
        withCenter: stand,
        radius: 5.7,
        startAngle: 90 - 90 * arm,
        endAngle: 90 + 90 * arm
      )

      path.move(to: NSPoint(x: stand.x, y: stand.y + 5.7))
      path.line(to: NSPoint(x: stand.x, y: stand.y + 5.7 + 2.6 * ramp(from: 0.55, to: 1)))

      path.stroke()
    }

    private func drawPlus(at center: NSPoint) {
      let turn = max(0, (progress - 0.58) / 0.42)
      guard turn > 0 else {
        return
      }

      let amount = 1 + 2.6 * pow(turn - 1, 3) + 1.6 * pow(turn - 1, 2)
      let arm = 2.45 * amount

      let path = NSBezierPath()
      path.lineWidth = 1.4
      path.lineCapStyle = .round

      for angle in [turn * .pi / 2, (turn - 1) * .pi / 2] {
        let delta = NSPoint(x: cos(angle) * arm, y: sin(angle) * arm)
        path.move(to: NSPoint(x: center.x + 7 - delta.x, y: center.y - 3.4 - delta.y))
        path.line(to: NSPoint(x: center.x + 7 + delta.x, y: center.y - 3.4 + delta.y))
      }

      path.stroke()
    }
  }
#endif
