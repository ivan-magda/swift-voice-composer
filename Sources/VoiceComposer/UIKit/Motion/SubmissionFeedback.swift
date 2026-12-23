#if canImport(UIKit)
  import UIKit

  /// Light circles the button that the user pressed while the app decides.
  /// The symbol takes off only after the app has accepted the result.
  @MainActor
  final class SubmissionFeedback {
    weak var source: PanelButton?
    /// Its symbol already flies on its own, so the departing copy goes without one.
    private(set) weak var launched: PanelButton?
    private(set) var rim: SubmissionRim?
    private(set) weak var flight: UIView?

    func update(in surface: ComposerSurface, from previous: ComposerState) {
      launched = nil

      let state = surface.state
      if state.submission != nil {
        // A panel can also return to the screen while the app is still deciding.
        if rim == nil, let source {
          cancel()
          begin(on: source, palette: state.configuration.theme.palette(for: source))
        }

        return
      }

      guard previous.submission != nil else {
        return
      }

      let button = source
      source = nil
      guard let button, surface.presented else {
        cancel()
        return
      }

      if state.notice == nil {
        launch(from: button, action: previous.configuration.submitAction, in: surface)
        cancelRim()
      } else {
        release(button)
      }
    }

    func cancel() {
      cancelRim()
      flight?.removeFromSuperview()
      flight = nil
    }

    func align() {
      rim?.align()
    }
  }

  // MARK: - Pending

  extension SubmissionFeedback {
    private static let press = "composerPending"

    private func begin(on button: PanelButton, palette: GlowPalette) {
      let moves = !UIAccessibility.isReduceMotionEnabled
      let rim = SubmissionRim(palette: palette, orbits: moves)
      button.layer.addSublayer(rim)
      rim.align()
      self.rim = rim

      guard moves else {
        return
      }

      let squeeze = CAKeyframeAnimation(keyPath: "transform.scale")
      squeeze.values = [1, 0.7, 0.86, 0.8]
      squeeze.keyTimes = [0, 0.3, 0.7, 1]
      squeeze.timingFunctions = Array(
        repeating: CAMediaTimingFunction(name: .easeInEaseOut),
        count: 3
      )
      squeeze.duration = 0.5
      squeeze.fillMode = .forwards
      squeeze.isRemovedOnCompletion = false
      button.imageView?.layer.add(squeeze, forKey: Self.press)
    }

    private func release(_ button: PanelButton) {
      rim?.fadeOut()
      rim = nil

      guard let symbol = button.imageView?.layer, symbol.animation(forKey: Self.press) != nil else {
        return
      }

      let scale = symbol.presentation()?.transform.m11 ?? 1
      symbol.removeAnimation(forKey: Self.press)
      symbol.add(.arrival(of: "transform.scale", from: scale, after: 0), forKey: "composerRelease")
    }

    private func cancelRim() {
      rim?.superlayer.flatMap { $0.delegate as? PanelButton }?
        .imageView?.layer.removeAnimation(forKey: Self.press)
      rim?.removeFromSuperlayer()
      rim = nil
    }
  }

  // MARK: - Accepted

  extension SubmissionFeedback {
    private func launch(
      from button: PanelButton,
      action: SubmitAction,
      in surface: ComposerSurface
    ) {
      guard !UIAccessibility.isReduceMotionEnabled,
        let symbol = button.imageView, let image = symbol.image
      else {
        return
      }

      let scale = symbol.layer.presentation()?.transform.m11 ?? 1
      let view = UIImageView(image: image.withRenderingMode(.alwaysTemplate))
      view.preferredSymbolConfiguration = symbol.preferredSymbolConfiguration
      view.bounds = symbol.bounds
      view.contentMode = .center
      view.center = symbol.convert(
        CGPoint(x: symbol.bounds.midX, y: symbol.bounds.midY),
        to: surface
      )
      view.tintColor = surface.state.configuration.theme.mainColor ?? surface.tintColor
      view.isAccessibilityElement = false
      view.transform = CGAffineTransform(scaleX: scale, y: scale)

      surface.addSubview(view)
      flight = view
      launched = button

      // It clears the button, whatever its size, before the microphone grows there.
      let sends = action == .send
      let height = button.bounds.height
      UIView.animate(withDuration: 0.32, delay: 0, options: .curveEaseOut) {
        view.center.y -= sends ? 1.25 * height : height
        view.transform = CGAffineTransform(scaleX: sends ? 0.9 : 1.1, y: 1.1)
      }

      UIView.animate(withDuration: 0.16, delay: 0.12, options: .curveEaseIn) {
        view.alpha = 0
      } completion: { _ in
        view.removeFromSuperview()
      }
    }
  }

  // MARK: - Rim

  /// A short trail of theme light on the edge of a button.
  final class SubmissionRim: CALayer {
    private let light = CAGradientLayer()
    private let trail = CAShapeLayer()

    init(palette: GlowPalette, orbits: Bool) {
      super.init()
      zPosition = 1

      light.type = .conic
      light.startPoint = CGPoint(x: 0.5, y: 0.5)
      light.endPoint = CGPoint(x: 1, y: 0.5)
      light.colors = palette.rim
      light.mask = trail

      trail.fillColor = nil
      trail.strokeColor = UIColor.white.cgColor
      trail.lineWidth = 2.5
      trail.lineCap = .round

      addSublayer(light)

      if orbits {
        orbit()
      }

      // An app that accepts at once should not see a flash of light.
      add(.appearance(after: 0.12), forKey: "composerEntrance")
    }

    override init(layer: Any) {
      super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(palette:orbits:)")
    }

    func align() {
      guard let bounds = superlayer?.bounds else {
        return
      }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      frame = bounds
      light.frame = bounds
      trail.frame = bounds

      let rect = bounds.insetBy(dx: 1.75, dy: 1.75)
      let radius = min(rect.width, rect.height) / 2
      // Two turns let the trail cross the start of the outline.
      let path = CGMutablePath()
      path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
      path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
      trail.path = path

      CATransaction.commit()
    }

    func fadeOut() {
      CATransaction.begin()
      CATransaction.setCompletionBlock { [weak self] in
        self?.removeFromSuperlayer()
      }

      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = presentation()?.opacity ?? opacity
      fade.toValue = 0
      fade.duration = 0.2

      opacity = 0
      add(fade, forKey: "composerEntrance")
      CATransaction.commit()
    }
  }

  // MARK: - Orbit

  extension SubmissionRim {
    private func orbit() {
      let head = CABasicAnimation(keyPath: "strokeEnd")
      head.fromValue = 0.17
      head.toValue = 0.67

      let tail = CABasicAnimation(keyPath: "strokeStart")
      tail.fromValue = 0
      tail.toValue = 0.5

      let turn = CAAnimationGroup()
      turn.animations = [head, tail]
      turn.duration = 1.25
      turn.repeatCount = .infinity
      // The app may take its time in the background.
      turn.isRemovedOnCompletion = false
      trail.add(turn, forKey: "composerOrbit")
    }
  }
#endif
