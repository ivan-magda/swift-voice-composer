#if canImport(UIKit)
  import UIKit

  final class RecordingTrack: UIControl {
    var onSeek: ((TimeInterval) -> Void)?
    let clock = UILabel()
    let elapsed = UILabel()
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
    /// Room at the trailing edge for the button that stands on the finished recording.
    var reservedWidth: CGFloat = 0 {
      didSet {
        if oldValue != reservedWidth {
          plotDirty = true
          setNeedsLayout()
        }
      }
    }

    private var recording = false
    private var theme = VoiceComposerTheme.accent
    private let dust = WaveformParticles()
    private static let playWidth: CGFloat = 42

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
      isEnabled = state.offersPlayback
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
      plotDirty = true
      setNeedsLayout()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
      super.traitCollectionDidChange(previous)
      let size = traitCollection.preferredContentSizeCategory
      let recolored = previous.map(traitCollection.hasDifferentColorAppearance) ?? true
      if previous?.preferredContentSizeCategory != size || recolored {
        // The bars leave room for the clock, which has just changed its size.
        plotDirty = true
        setNeedsLayout()
      }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil {
        recordingLight.layer.removeAllAnimations()
      }
    }

    var playArea: CGRect {
      CGRect(x: 0, y: bounds.midY - 22, width: Self.playWidth, height: 44)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
      // A tap on the digits, or just beside the play button, is not a jump to the start.
      guard touch.location(in: self).x >= content.minX - 10 else {
        return false
      }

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
    /// The digits change during playback, but the badge keeps room for the whole duration.
    private var clockWidth: CGFloat {
      clockWidth(for: duration)
    }

    private func clockWidth(for duration: TimeInterval) -> CGFloat {
      let digits = Waveform.time(duration) as NSString
      return ceil(digits.size(withAttributes: [.font: clock.font as Any]).width)
    }

    /// The timeline that a touch moves along. The bars fill it from edge to edge.
    private var content: CGRect {
      let start = Self.playWidth + clockWidth + 12
      let end = bounds.maxX - max(16, reservedWidth + 4)
      return CGRect(x: start, y: 0, width: max(1, end - start), height: bounds.height)
    }

    /// Counts on the longest take the host allows, so the answer holds while the time grows.
    func timelineWidth(
      in width: CGFloat,
      beside button: CGFloat,
      limit: TimeInterval
    ) -> CGFloat {
      let clock = clockWidth(for: min(limit, 5999))
      return width - Self.playWidth - clock - 12 - button - 2 * PanelMetrics.actionInset - 4
    }

    private func positionClocks() {
      // The capsule may be mid-flight. Its labels belong at their final places right away.
      UIView.performWithoutAnimation {
        clock.sizeToFit()
        elapsed.sizeToFit()
        if !reviewing {
          // Leaving digits fade where they were read, not where a narrower capsule ends.
          elapsed.center = CGPoint(x: bounds.maxX - 14 - elapsed.bounds.midX, y: bounds.midY)
        }

        clock.center = CGPoint(x: Self.playWidth + clock.bounds.midX, y: bounds.midY)
      }
    }

    private func redrawOverview() {
      let path = UIBezierPath()
      for bar in bars {
        path.append(UIBezierPath(roundedRect: bar, cornerRadius: bar.width / 2))
      }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      overview.frame = bounds

      waveform.frame = bounds
      waveform.path = path.cgPath
      waveform.fillColor = resolved(.label.withAlphaComponent(0.3))

      elapsedWaveform.frame = bounds
      elapsedWaveform.path = path.cgPath
      elapsedWaveform.fillColor = resolved(tintColor)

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

    private var bars: [CGRect] {
      let count = max(1, Int(content.width / LiveWaveform.pitch))
      let gap = (content.width - CGFloat(count) * LiveWaveform.pitch) / 2
      let peaks = Waveform.peaks(of: levels, columns: count)

      return peaks.enumerated().map { index, peak in
        let height = Waveform.height(for: peak)
        return CGRect(
          x: content.minX + gap + CGFloat(index) * LiveWaveform.pitch,
          y: bounds.midY - height / 2,
          width: LiveWaveform.barWidth,
          height: height
        )
      }
    }

    private func resolved(_ color: UIColor) -> CGColor {
      color.resolvedColor(with: traitCollection).cgColor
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

    /// A pale capsule would fall apart unseen, so it leaves in the light of the theme.
    func draw(in context: CGContext, symbol: UIImage?, ignited: Bool) {
      let radius = min(layer.cornerRadius, bounds.height / 2)
      context.addPath(UIBezierPath(roundedRect: bounds, cornerRadius: radius).cgPath)
      context.clip()

      if ignited {
        fillWithLight(context)
      } else {
        context.setFillColor(resolved(.composerSurface))
        context.fill(bounds)
      }

      drawBars(in: context, ignited: ignited)

      let ink: UIColor = ignited ? .white : .label.resolvedColor(with: traitCollection)
      let digits = clock.text.map { $0 as NSString }
      digits?.draw(
        at: clock.frame.origin,
        withAttributes: [.font: clock.font as Any, .foregroundColor: ink]
      )

      if let symbol {
        let origin = CGPoint(
          x: playArea.midX - symbol.size.width / 2,
          y: playArea.midY - symbol.size.height / 2
        )
        symbol.withTintColor(ink, renderingMode: .alwaysOriginal).draw(at: origin)
      }
    }

    private func fillWithLight(_ context: CGContext) {
      let palette = theme.palette(for: self)
      let colors = (0...6).map { palette.bar(at: CGFloat($0) / 6) } as CFArray
      guard let light = CGGradient(colorsSpace: nil, colors: colors, locations: nil) else {
        return
      }

      context.drawLinearGradient(
        light,
        start: .zero,
        end: CGPoint(x: bounds.maxX, y: 0),
        options: []
      )
    }

    private func drawBars(in context: CGContext, ignited: Bool) {
      let shape = UIBezierPath()
      for bar in bars {
        shape.append(UIBezierPath(roundedRect: bar, cornerRadius: bar.width / 2))
      }

      context.setFillColor(
        ignited ? UIColor.white.cgColor : resolved(.label.withAlphaComponent(0.3))
      )
      context.addPath(shape.cgPath)
      context.fillPath()

      guard !ignited, playbackMask.frame.width > 0 else {
        return
      }

      context.saveGState()
      context.clip(to: playbackMask.frame)
      context.setFillColor(resolved(tintColor))
      context.addPath(shape.cgPath)
      context.fillPath()
      context.restoreGState()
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
