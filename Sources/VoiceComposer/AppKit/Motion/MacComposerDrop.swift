#if os(macOS)
  import AppKit

  /// The moving surface is separate from the final card. Its text never stretches
  /// through the narrow neck of the drop, and the text system keeps its final width.
  final class ComposerDrop: NSView {
    private let material: NSView
    private let clock = ComposerDisplayLink()
    private weak var source: NSView?
    private weak var destination: NSView?
    private var flight = DropFlight.card
    private var start: CFTimeInterval = 0

    override init(frame: NSRect) {
      if #available(macOS 26, *) {
        material = NSGlassEffectView()
      } else {
        let effect = NSVisualEffectView()
        effect.blendingMode = .withinWindow
        effect.material = .popover
        effect.wantsLayer = true
        effect.layer?.masksToBounds = true
        material = effect
      }

      super.init(frame: frame)
      isHidden = true
      addSubview(material)
      setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      nil
    }

    func rise(_ flight: DropFlight, from source: NSView, into destination: NSView) {
      stop()
      guard window != nil, !destination.isHidden, !destination.bounds.isEmpty else {
        return
      }

      self.flight = flight
      self.source = source
      self.destination = destination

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
      guard let source, let destination, !destination.isHidden, window != nil,
        !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
        time - start < flight.duration
      else {
        stop()
        return
      }

      let sample = flight.sample(
        after: time - start,
        source: source.frame,
        target: destination.frame
      )

      frame = sample.rect
      material.frame = bounds

      let corner = min(bounds.width, bounds.height, 2 * PanelMetrics.cornerRadius) / 2
      if #available(macOS 26, *), let glass = material as? NSGlassEffectView {
        glass.cornerRadius = corner
      } else {
        material.layer?.cornerRadius = corner
      }

      alphaValue = 1 - sample.reveal
      destination.alphaValue = sample.reveal
    }
  }
#endif
