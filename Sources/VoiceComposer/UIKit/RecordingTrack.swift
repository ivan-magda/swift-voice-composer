#if canImport(UIKit)
  import UIKit

  final class RecordingTrack: UIControl {
    var onSeek: ((TimeInterval) -> Void)?
    private let time = UILabel()
    private var duration: TimeInterval = 0
    private var position: TimeInterval = 0
    private var preview: TimeInterval?
    private var levels: [Float] = []
    private var reviewing = false
    private weak var dust: CALayer?

    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .secondarySystemBackground
      layer.cornerRadius = 23
      layer.cornerCurve = .continuous
      clipsToBounds = true
      contentMode = .redraw
      time.font = .monospacedDigitSystemFont(ofSize: 14, weight: .medium)
      time.textColor = .label
      time.adjustsFontForContentSizeCategory = true
      time.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
        for: time.font,
        maximumPointSize: 19
      )
      time.isAccessibilityElement = false
      addSubview(time)
      accessibilityIdentifier = "voiceComposer.track"
      isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    func update(_ state: ComposerState) {
      reviewing = state.showsPlayer
      isEnabled = state.canPlay
      if !isEnabled {
        preview = nil
      }
      duration = state.voice?.duration ?? 0
      position = state.position
      levels = state.voice?.levels ?? []
      accessibilityLabel = reviewing ? ComposerLabel.seek.title : ComposerLabel.recording.title
      accessibilityTraits = isEnabled ? .adjustable : .staticText
      refresh()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      time.sizeToFit()
      time.center = CGPoint(x: bounds.maxX - 12 - time.bounds.midX, y: bounds.midY)
      setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
      if !reviewing {
        UIColor.systemRed.setFill()
        UIBezierPath(ovalIn: CGRect(x: 14, y: bounds.midY - 4, width: 8, height: 8)).fill()
      }

      for bar in bars {
        let played =
          duration > 0
          && (bar.midX - content.minX) < content.width * (preview ?? position) / duration
        let color = reviewing && !played ? tintColor.withAlphaComponent(0.64) : tintColor
        color?.setFill()
        UIBezierPath(roundedRect: bar, cornerRadius: 1.25).fill()
      }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
      updatePreview(touch)
      return isEnabled
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
      updatePreview(touch)
      return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
      guard let preview else {
        return
      }

      self.preview = nil
      onSeek?(preview)
      refresh()
    }

    override func cancelTracking(with event: UIEvent?) {
      preview = nil
      refresh()
    }

    override func accessibilityIncrement() {
      onSeek?(min(duration, position + 5))
    }

    override func accessibilityDecrement() {
      onSeek?(max(0, position - 5))
    }
  }

  // MARK: - Drawing

  extension RecordingTrack {
    private var content: CGRect {
      let start: CGFloat = reviewing ? 44 : 32
      return CGRect(
        x: start,
        y: 0,
        width: max(1, time.frame.minX - start - 8),
        height: bounds.height
      )
    }

    private var bars: [CGRect] {
      let count = max(1, Int(content.width / 4))
      let peaks = Waveform.peaks(levels, columns: count)
      return peaks.enumerated().map { index, peak in
        let height = 3 + peak * 26
        return CGRect(
          x: content.minX + CGFloat(index) * 4,
          y: bounds.midY - height / 2,
          width: 2.5,
          height: height
        )
      }
    }

    private func updatePreview(_ touch: UITouch) {
      let fraction = (touch.location(in: self).x - content.minX) / content.width
      preview = max(0, min(1, fraction)) * duration
      refresh()
    }

    private func refresh() {
      let seconds = preview ?? (reviewing && position > 0 ? position : duration)
      time.text = Waveform.time(seconds)
      accessibilityValue = time.text
      setNeedsLayout()
      setNeedsDisplay()
    }

    func scatter(in container: UIView) {
      particles(in: container, returning: false)
    }

    func assemble(in container: UIView) {
      particles(in: container, returning: true)
    }

    private func particles(in container: UIView, returning: Bool) {
      dust?.removeFromSuperlayer()
      let parent = CALayer()
      dust = parent
      parent.frame = container.bounds
      container.layer.addSublayer(parent)
      CATransaction.begin()
      CATransaction.setCompletionBlock {
        parent.removeFromSuperlayer()
      }

      let start = CACurrentMediaTime()
      for (index, bar) in bars.enumerated() {
        let count = max(2, Int(bar.height / 3))
        for row in 0..<count {
          let point = CGPoint(x: bar.midX, y: bar.minY + CGFloat(row) * 3)
          let origin = convert(point, to: container)
          let seed = CGFloat(index * 13 + row * 47)
          let target = CGPoint(
            x: origin.x + 28 * sin(seed),
            y: origin.y - 8 - 34 * abs(cos(seed * 3))
          )
          let dot = CALayer()
          dot.bounds = CGRect(x: 0, y: 0, width: 2, height: 2)
          dot.cornerRadius = 1
          dot.backgroundColor = tintColor.cgColor
          dot.position = origin
          dot.opacity = 0
          parent.addSublayer(dot)

          let motion = CABasicAnimation(keyPath: "position")
          motion.fromValue = returning ? target : origin
          motion.toValue = returning ? origin : target
          let fade = CABasicAnimation(keyPath: "opacity")
          fade.fromValue = returning ? 0 : 1
          fade.toValue = returning ? 1 : 0
          let group = CAAnimationGroup()
          group.animations = [motion, fade]
          group.duration = returning ? 0.22 : 0.34
          group.beginTime =
            start + (returning ? 0.15 : 0.23) * (bar.midX - content.minX) / content.width
          group.fillMode = .backwards
          dot.add(group, forKey: "wave")
        }
      }
      CATransaction.commit()
    }
  }
#endif
