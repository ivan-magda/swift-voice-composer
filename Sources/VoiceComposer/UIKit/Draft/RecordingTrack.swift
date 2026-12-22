#if canImport(UIKit)
  import UIKit

  final class RecordingTrack: UIControl {
    var onSeek: ((TimeInterval) -> Void)?
    let clock = UILabel()
    let elapsed = UILabel()
    let playBubble = UIView()
    let recordingLight = UIView()
    let live = LiveWaveform()
    let overview = CALayer()
    let waveform = CAShapeLayer()
    let elapsedWaveform = CAShapeLayer()
    let playbackMask = CALayer()
    private var lastPlotSize: CGSize = .zero
    var plotDirty = true
    private var duration: TimeInterval = 0
    private var position: TimeInterval = 0
    private var preview: TimeInterval?
    private var levels: [Float] = []
    var reviewing = false
    private var recording = false
    private var theme = VoiceComposerTheme.accent
    private let dust = WaveformParticles()

    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .composerSurface
      layer.cornerRadius = PanelMetrics.cornerRadius
      layer.cornerCurve = .continuous
      clipsToBounds = true
      configureWaveforms()
      configureClocks()
      accessibilityIdentifier = "voiceComposer.track"
      isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    func update(_ state: ComposerState) {
      dust.update(state)
      theme = state.configuration.theme
      isEnabled = state.canPlay
      if !isEnabled {
        preview = nil
      }

      // Preparing another take keeps the finished one on screen until new audio arrives.
      guard state.stage != .preparing else {
        return
      }

      let starts = state.stage == .recording && !recording
      let changesMode = reviewing != state.showsPlayer || starts
      let samples = state.voice?.levels ?? []
      recording = state.stage == .recording
      reviewing = state.showsPlayer
      plotDirty = plotDirty || changesMode || samples.count != levels.count
      duration = state.voice?.duration ?? 0
      position = state.position
      levels = samples

      if starts {
        live.begin(with: samples, duration: duration)
      } else if recording, let level = samples.last {
        live.append(level, at: duration)
      }

      updateLight(active: recording)
      if changesMode {
        exchangeFaces()
      }

      accessibilityLabel = reviewing ? ComposerLabel.seek.title : ComposerLabel.recording.title
      accessibilityTraits = isEnabled ? .adjustable : .staticText
      refresh()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      recordingLight.frame = CGRect(x: 15, y: bounds.midY - 4.5, width: 9, height: 9)
      positionClocks()
      updateBorder()

      if recording {
        let start = recordingLight.frame.maxX + 9
        let end = elapsed.frame.minX - 9
        let palette = theme.palette(for: self)
        live.layout(
          in: CGRect(x: start, y: 0, width: max(0, end - start), height: bounds.height),
          colors: (0...6).map { palette.bar(at: CGFloat($0) / 6) },
          animated: window != nil && !UIAccessibility.isReduceMotionEnabled
        )
      } else if plotDirty || lastPlotSize != bounds.size {
        redrawOverview()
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
      // The symbol opens the badge and the digits follow it.
      let center = useCentralClock ? bounds.midX - (clockWidth + 6) / 2 : 22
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
      bounds.width >= badgeWidth + 100
        && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
    }

    /// The digits change during playback, but the badge keeps room for the whole duration.
    private var clockWidth: CGFloat {
      let digits = Waveform.time(duration) as NSString
      return ceil(digits.size(withAttributes: [.font: clock.font as Any]).width)
    }

    private var badgeWidth: CGFloat {
      clockWidth + 38
    }

    var playerColor: UIColor {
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
      CGRect(x: 14, y: 0, width: max(1, bounds.maxX - 28), height: bounds.height)
    }

    private func positionClocks() {
      // The capsule may be mid-flight. Its labels belong at their final places right away.
      UIView.performWithoutAnimation {
        clock.sizeToFit()
        elapsed.sizeToFit()
        elapsed.center = CGPoint(x: bounds.maxX - 14 - elapsed.bounds.midX, y: bounds.midY)

        let wide = useCentralClock
        let middle = wide ? bounds.midX + 10 : content.maxX - 4 - clock.bounds.midX
        clock.center = CGPoint(x: middle, y: bounds.midY)
        playBubble.bounds.size = CGSize(width: badgeWidth, height: 30)
        playBubble.center = CGPoint(x: bounds.midX, y: bounds.midY)
        playBubble.isHidden = !wide || !reviewing
        playBubble.backgroundColor = playerColor
      }
    }

    private func redrawOverview() {
      let path = UIBezierPath()
      for bar in bars {
        path.append(UIBezierPath(roundedRect: bar, cornerRadius: bar.width / 2))
      }
      for edge in [content.minX - 5, content.maxX + 2.5] {
        let rect = CGRect(x: edge, y: bounds.midY - 7, width: 2.5, height: 14)
        path.append(UIBezierPath(roundedRect: rect, cornerRadius: 1.25))
      }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      overview.frame = bounds
      waveform.frame = bounds
      waveform.path = path.cgPath
      waveform.fillColor = UIColor.white.withAlphaComponent(0.5).cgColor
      elapsedWaveform.frame = bounds
      elapsedWaveform.path = path.cgPath
      elapsedWaveform.fillColor = UIColor.white.cgColor
      CATransaction.commit()
      lastPlotSize = bounds.size
      plotDirty = false
    }

    private func updateMask() {
      let progress = duration > 0 ? (preview ?? position) / duration : 0
      let width = progress > 0 ? content.minX + content.width * progress : 0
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
      let start = useCentralClock ? content.minX + 2 : max(43, content.minX)
      let end = useCentralClock ? content.maxX - 2 : max(start + 1, clock.frame.minX - 7)
      let count = max(1, Int((end - start) / LiveWaveform.pitch))
      let gap = (end - start - CGFloat(count) * LiveWaveform.pitch) / 2
      let peaks = Waveform.peaks(levels, columns: count)
      return peaks.enumerated().compactMap { index, peak in
        let height = Waveform.height(peak)
        let bar = CGRect(
          x: start + gap + CGFloat(index) * LiveWaveform.pitch,
          y: bounds.midY - height / 2,
          width: LiveWaveform.barWidth,
          height: height
        )
        // A bar cut by the badge reads as a drawing error.
        let badge = playBubble.frame.insetBy(dx: -3, dy: -bounds.height)
        return useCentralClock && bar.intersects(badge) ? nil : bar
      }
    }

    private func updatePreview(_ touch: UITouch) {
      let fraction = (touch.location(in: self).x - content.minX) / content.width
      preview = max(0, min(1, fraction)) * duration
      refresh()
    }

    private func refresh() {
      let seconds = preview ?? (reviewing && position > 0 ? position : duration)
      let digits = Waveform.time(seconds)
      if clock.text != digits {
        clock.text = digits
        accessibilityValue = digits
      }
      if recording {
        elapsed.text = Waveform.elapsed(duration)
      }
      setNeedsLayout()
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
