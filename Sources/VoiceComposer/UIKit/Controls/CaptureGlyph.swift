#if canImport(UIKit)
  import UIKit

  /// Two strokes can read as a pause sign or as the sides of a microphone.
  /// Their endpoints curl in first. The stand, stem and badge follow in that order.
  final class CaptureGlyph: UIView {
    private let sides = [CAShapeLayer(), CAShapeLayer()]
    private let stand = CAShapeLayer()
    private let stem = CAShapeLayer()
    private let badge = CAShapeLayer()
    private var target: CGFloat = 1
    private var origin: CGFloat = 1
    private var elapsed: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var amount: CGFloat = 1

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
      isAccessibilityElement = false

      for stroke in sides + [stand, stem, badge] {
        stroke.lineCap = .round
        stroke.lineJoin = .round
        stroke.fillColor = nil
        stroke.lineWidth = 1.9
        layer.addSublayer(stroke)
      }

      badge.path = cross()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    func showMicrophone(_ microphone: Bool, animated: Bool) {
      let end: CGFloat = microphone ? 1 : 0
      guard end != target || !animated else {
        return
      }

      target = end
      guard animated, window != nil, !UIAccessibility.isReduceMotionEnabled else {
        settle()
        return
      }

      origin = amount
      elapsed = CACurrentMediaTime()
      if link == nil {
        let driver = CADisplayLink(target: self, selector: #selector(step(_:)))
        link = driver
        driver.add(to: .main, forMode: .common)
      }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil {
        settle()
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      render()
    }

    override func tintColorDidChange() {
      super.tintColorDidChange()
      render()
    }
  }

  // MARK: - Contours

  extension CaptureGlyph {
    private func settle() {
      link?.invalidate()
      link = nil
      amount = target
      render()
    }

    @objc private func step(_ display: CADisplayLink) {
      let time = (display.targetTimestamp - elapsed) / 0.45
      if time >= 1 || window == nil || UIAccessibility.isReduceMotionEnabled {
        settle()
        return
      }

      amount = origin + (target - origin) * max(0, time)
      render()
    }

    private func stage(from start: CGFloat, to end: CGFloat) -> CGFloat {
      let value = max(0, min(1, (amount - start) / (end - start)))
      return value * value * (3 - 2 * value)
    }

    /// White on the recording red. The ink turns early, together with the button under it.
    private var ink: UIColor {
      let rest = tintColor.resolvedColor(with: traitCollection)
      let turn = target == 1 ? stage(from: 0, to: 0.5) : stage(from: 0.5, to: 1)
      var red: CGFloat = 0
      var green: CGFloat = 0
      var blue: CGFloat = 0
      var alpha: CGFloat = 0
      guard rest.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
        return rest
      }

      return UIColor(
        red: 1 + (red - 1) * turn,
        green: 1 + (green - 1) * turn,
        blue: 1 + (blue - 1) * turn,
        alpha: 1 + (alpha - 1) * turn
      )
    }

    private func render() {
      guard !bounds.isEmpty else {
        return
      }

      let progress = stage(from: 0, to: 1)
      let center = CGPoint(x: bounds.midX - 2.4 * progress, y: bounds.midY - 3.6 * progress)
      let ink = ink.cgColor

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      defer { CATransaction.commit() }

      drawSides(at: center, progress: progress, ink: ink)
      drawStand(at: center, ink: ink)
      drawBadge(at: center, ink: ink)
    }

    private func drawSides(at center: CGPoint, progress: CGFloat, ink: CGColor) {
      let radius = 5.6 - 1.2 * progress
      let straight = 6.1 - 2.6 * progress
      let curl = stage(from: 0.10, to: 0.80)
      let top = center.y - straight
      let bottom = center.y + straight

      for (index, side) in sides.enumerated() {
        let direction: CGFloat = index == 0 ? -1 : 1
        let extent = direction * radius
        let axis = center.x + extent

        let path = CGMutablePath()
        path.move(to: CGPoint(x: axis - extent * curl, y: top - radius * curl))
        path.addQuadCurve(
          to: CGPoint(x: axis, y: top),
          control: CGPoint(x: axis, y: top - radius * curl)
        )
        path.addLine(to: CGPoint(x: axis, y: bottom))
        path.addQuadCurve(
          to: CGPoint(x: axis - extent * curl, y: bottom + radius * curl),
          control: CGPoint(x: axis, y: bottom + radius * curl)
        )

        side.path = path
        side.lineWidth = 5.5 - 3.6 * stage(from: 0, to: 0.7)
        side.strokeColor = ink
      }
    }

    private func drawStand(at center: CGPoint, ink: CGColor) {
      let axis = center.x
      let top = center.y + 3.3
      let path = CGMutablePath()
      path.addArc(
        center: CGPoint(x: axis, y: top),
        radius: 8,
        startAngle: 0,
        endAngle: .pi,
        clockwise: false
      )

      stand.path = path
      stand.strokeColor = ink

      let growth = stage(from: 0.4, to: 0.94)
      stand.strokeStart = (1 - growth) / 2
      stand.strokeEnd = (1 + growth) / 2
      stand.opacity = Float(min(1, growth * 10))

      let base = CGMutablePath()
      base.move(to: CGPoint(x: axis, y: top + 8))
      base.addLine(to: CGPoint(x: axis, y: top + 12))

      stem.path = base
      stem.strokeColor = ink
      stem.strokeEnd = stage(from: 0.55, to: 1)
      stem.opacity = Float(min(1, stem.strokeEnd * 10))
    }

    private func drawBadge(at center: CGPoint, ink: CGColor) {
      let arrival = stage(from: 0.6, to: 1)
      let scale = max(0.01, 1 - exp(-5 * arrival) * cos(8 * arrival))

      badge.position = CGPoint(x: center.x + 10, y: center.y - 5)
      badge.strokeColor = ink
      badge.opacity = Float(min(1, arrival * 6))

      let rotation = CGAffineTransform(rotationAngle: (arrival - 1) * .pi / 2)
      badge.setAffineTransform(rotation.scaledBy(x: scale, y: scale))
    }

    private func cross() -> CGPath {
      let path = CGMutablePath()
      path.move(to: CGPoint(x: -3, y: 0))
      path.addLine(to: CGPoint(x: 3, y: 0))
      path.move(to: CGPoint(x: 0, y: -3))
      path.addLine(to: CGPoint(x: 0, y: 3))
      return path
    }
  }
#endif
