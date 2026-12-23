#if os(macOS)
  import AppKit

  /// The moving surface is separate from the final one. Its text never stretches
  /// through the narrow neck of the drop, and the text system keeps its final width.
  final class ComposerDrop: PanelBackground {
    /// Glass opens into a tool above the card.
    private let glass: NSView
    /// Light leaves the microphone and opens where the words will come.
    private let light = CAGradientLayer()
    /// The light has no edge. It is dense in the middle and thins out toward its outline.
    private let softness = CAGradientLayer()
    private let clock = ComposerDisplayLink()
    private weak var source: NSView?
    private weak var destination: NSView?
    private var flight = DropFlight.card
    private var start: CFTimeInterval = 0

    override init(frame: NSRect) {
      if #available(macOS 26, *) {
        glass = NSGlassEffectView()
      } else {
        let effect = NSVisualEffectView()
        effect.blendingMode = .withinWindow
        effect.material = .popover
        effect.wantsLayer = true
        effect.layer?.masksToBounds = true
        glass = effect
      }

      super.init(frame: frame)
      isHidden = true
      addSubview(glass)

      light.startPoint = CGPoint(x: 0, y: 0)
      light.endPoint = CGPoint(x: 1, y: 1)

      softness.type = .radial
      softness.colors = [0.95, 0.8, 0].map { CGColor(gray: 0, alpha: $0) }
      softness.locations = [0, 0.45, 1]
      softness.startPoint = CGPoint(x: 0.5, y: 0.5)
      softness.endPoint = CGPoint(x: 1, y: 1)
      light.mask = softness
      layer?.addSublayer(light)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    func rise(
      _ flight: DropFlight,
      from source: NSView,
      into destination: NSView,
      palette: GlowPalette
    ) {
      stop()
      guard window != nil, !destination.isHidden, !destination.bounds.isEmpty else {
        return
      }

      self.flight = flight
      self.source = source
      self.destination = destination

      glass.isHidden = flight == .card
      light.isHidden = flight != .card
      light.colors = palette.rim

      start = CACurrentMediaTime()
      isHidden = false
      render(at: start)

      clock.start(in: self, framesPerSecond: 120) { [weak self] time in
        self?.render(at: time)
      }
    }

    func stop() {
      clock.stop()
      destination?.alphaValue = 1
      destination = nil
      source = nil
      isHidden = true
    }
  }

  // MARK: - Flight

  extension ComposerDrop {
    private func render(at time: CFTimeInterval) {
      guard let surface = superview, let source, let destination, !destination.isHidden,
        window != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
        time - start < flight.duration
      else {
        stop()
        return
      }

      let elapsed = time - start
      let sample = flight.sample(
        after: elapsed,
        source: source.convert(source.bounds, to: surface),
        target: destination.convert(destination.bounds, to: surface)
      )

      frame = sample.rect
      if flight == .card {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        light.frame = bounds.insetBy(dx: -bounds.height / 3, dy: -bounds.height / 3)
        softness.frame = light.bounds
        CATransaction.commit()

        // The invitation to speak leaves before the light opens over its place.
        alphaValue = 1 - sample.spread
        destination.alphaValue = max(1 - elapsed / 0.1, sample.reveal)
        return
      }

      glass.frame = bounds
      let corner = min(bounds.width, bounds.height, 2 * PanelMetrics.cornerRadius) / 2
      if #available(macOS 26, *), let glass = glass as? NSGlassEffectView {
        glass.cornerRadius = corner
      } else {
        glass.layer?.cornerRadius = corner
      }

      alphaValue = 1 - sample.reveal
      destination.alphaValue = sample.reveal
    }
  }
#endif
