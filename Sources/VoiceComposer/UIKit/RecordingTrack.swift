#if canImport(UIKit)
  import UIKit

  final class RecordingTrack: UIControl {
    var onSeek: ((TimeInterval) -> Void)?
    private let time = UILabel()
    private let playBubble = UIView()
    private let recordingLight = UIView()
    private let waveform = CAShapeLayer()
    private let elapsedWaveform = CAShapeLayer()
    private let playbackMask = CALayer()
    private var lastPlotSize: CGSize = .zero
    private var plotDirty = true
    private var duration: TimeInterval = 0
    private var position: TimeInterval = 0
    private var preview: TimeInterval?
    private var levels: [Float] = []
    private var reviewing = false
    private let dust = WaveformParticles()

    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .secondarySystemBackground
      layer.cornerRadius = 23
      layer.cornerCurve = .continuous
      clipsToBounds = true
      waveform.lineCap = .round
      elapsedWaveform.lineCap = .round
      playbackMask.backgroundColor = UIColor.black.cgColor
      elapsedWaveform.mask = playbackMask
      layer.addSublayer(waveform)
      layer.addSublayer(elapsedWaveform)
      playBubble.isUserInteractionEnabled = false
      playBubble.layer.cornerRadius = 15
      playBubble.layer.cornerCurve = .continuous
      playBubble.layer.borderWidth = 0.5
      playBubble.layer.borderColor = UIColor.white.withAlphaComponent(0.45).cgColor
      addSubview(playBubble)

      recordingLight.isUserInteractionEnabled = false
      recordingLight.backgroundColor = .systemRed
      recordingLight.layer.cornerRadius = 4.5
      addSubview(recordingLight)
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
      dust.update(state)
      let changesMode = reviewing != state.showsPlayer
      reviewing = state.showsPlayer
      plotDirty = plotDirty || changesMode || state.voice?.levels.count != levels.count
      isEnabled = state.canPlay
      if !isEnabled {
        preview = nil
      }
      updateLight(active: state.stage == .recording)
      duration = state.voice?.duration ?? 0
      position = state.position
      levels = state.voice?.levels ?? []
      if changesMode {
        let target: UIColor = reviewing ? playerColor : .secondarySystemBackground
        UIView.animate(
          withDuration: UIAccessibility.isReduceMotionEnabled ? 0.12 : 0.28,
          delay: 0,
          options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
          self.backgroundColor = target
        }
        time.textColor = reviewing ? .white : .label
        plotDirty = true
      }
      accessibilityLabel = reviewing ? ComposerLabel.seek.title : ComposerLabel.recording.title
      accessibilityTraits = isEnabled ? .adjustable : .staticText
      refresh()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      recordingLight.frame = CGRect(x: 15, y: bounds.midY - 4.5, width: 9, height: 9)
      time.sizeToFit()
      positionClock()
      if plotDirty || lastPlotSize != bounds.size {
        redrawWaveform()
      }
      updateMask()
    }

    override func tintColorDidChange() {
      super.tintColorDidChange()
      if reviewing {
        backgroundColor = playerColor
      }
      plotDirty = true
      setNeedsLayout()
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil {
        recordingLight.layer.removeAllAnimations()
      }
    }

    var playArea: CGRect {
      let center = useCentralClock ? bounds.midX - 18 : 22
      return CGRect(x: center - 22, y: bounds.midY - 22, width: 44, height: 44)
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
    private var useCentralClock: Bool {
      reviewing && bounds.width >= 170
        && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    private var playerColor: UIColor {
      let accent = tintColor.resolvedColor(with: traitCollection)
      var hue: CGFloat = 0
      var saturation: CGFloat = 0
      var brightness: CGFloat = 0
      guard accent.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil),
        saturation > 0.22
      else {
        return .systemIndigo
      }

      return UIColor(
        hue: hue,
        saturation: max(0.72, saturation),
        brightness: min(0.83, brightness),
        alpha: 1
      )
    }

    private var content: CGRect {
      let start: CGFloat = reviewing ? 12 : 33
      let end = reviewing ? bounds.maxX - 12 : bounds.maxX - 64
      return CGRect(x: start, y: 0, width: max(1, end - start), height: bounds.height)
    }

    private func positionClock() {
      let wide = useCentralClock
      let center = wide ? bounds.midX + 10 : bounds.maxX - 12 - time.bounds.midX
      time.center = CGPoint(x: center, y: bounds.midY)
      let width = time.bounds.width + 42
      playBubble.frame = CGRect(
        x: bounds.midX - width / 2,
        y: bounds.midY - 15,
        width: width,
        height: 30
      )
      playBubble.isHidden = !wide
      playBubble.backgroundColor = playerColor
    }

    private func redrawWaveform() {
      let path = UIBezierPath()
      for bar in bars {
        path.append(UIBezierPath(roundedRect: bar, cornerRadius: bar.width / 2))
      }
      if reviewing {
        for edge in [content.minX - 3, content.maxX + 3] {
          let rect = CGRect(x: edge, y: bounds.midY - 6, width: 2.5, height: 12)
          path.append(UIBezierPath(roundedRect: rect, cornerRadius: 1.25))
        }
      }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      waveform.frame = bounds
      waveform.path = path.cgPath
      waveform.fillColor =
        reviewing ? UIColor.white.withAlphaComponent(0.5).cgColor : tintColor.cgColor
      elapsedWaveform.frame = bounds
      elapsedWaveform.path = path.cgPath
      elapsedWaveform.fillColor = UIColor.white.cgColor
      CATransaction.commit()
      lastPlotSize = bounds.size
      plotDirty = false
    }

    private func updateMask() {
      let progress = duration > 0 ? (preview ?? position) / duration : 0
      let width = reviewing && progress > 0 ? content.minX + content.width * progress : 0
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      playbackMask.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
      CATransaction.commit()
    }

    private func updateLight(active: Bool) {
      recordingLight.isHidden = !active
      guard active, window != nil, !UIAccessibility.isReduceMotionEnabled else {
        recordingLight.layer.removeAllAnimations()
        return
      }

      guard recordingLight.layer.animation(forKey: "blink") == nil else {
        return
      }

      let blink = CABasicAnimation(keyPath: "opacity")
      blink.fromValue = 1
      blink.toValue = 0.26
      blink.duration = 0.54
      blink.autoreverses = true
      blink.repeatCount = .infinity
      blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      recordingLight.layer.add(blink, forKey: "blink")
    }

    private var bars: [CGRect] {
      let start = reviewing && !useCentralClock ? max(43, content.minX) : content.minX
      let end = reviewing && !useCentralClock ? max(start + 1, time.frame.minX - 7) : content.maxX
      let count = max(1, Int((end - start) / 3.6))
      let peaks = Waveform.peaks(levels, columns: count)
      return peaks.enumerated().map { index, peak in
        let height = 3 + peak * 26
        return CGRect(
          x: start + CGFloat(index) * 3.6,
          y: bounds.midY - height / 2,
          width: 2.25,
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

    func scatter(in container: ComposerSurface) {
      dust.move(in: container, returning: false)
    }

    func assemble(in container: ComposerSurface) {
      dust.move(in: container, returning: true)
    }

    func reanchor(in container: ComposerSurface) {
      dust.reanchor(in: container)
    }

    func cancelParticles() {
      dust.cancel()
    }
  }
#endif
