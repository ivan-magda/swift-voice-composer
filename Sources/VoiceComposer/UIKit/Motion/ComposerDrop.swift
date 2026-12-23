#if canImport(UIKit)
  import UIKit

  /// Only the shell stretches during lift-off. TextKit lays out the words once, at full width.
  /// The card is uncovered by the drop's own outline, so there is never a second edge.
  @MainActor
  final class ComposerDrop {
    private static let shadow: Float = 0.1
    private let clock = ComposerDisplayLink()
    private weak var target: UIView?
    private weak var origin: UIView?
    private var shape: UIView?
    private var start: CFTimeInterval?
    private var outline: CAShapeLayer?

    var isRising: Bool { shape != nil }

    func rise(_ flight: DropFlight, from source: UIView, into destination: UIView) {
      stop()
      guard let parent = destination.superview, destination.window != nil,
        !destination.isHidden, !destination.bounds.isEmpty, !UIAccessibility.isReduceMotionEnabled
      else {
        return
      }

      let shell = flight == .card ? makeCard() : makeGlass(accent: destination.tintColor)
      parent.insertSubview(shell, belowSubview: destination)

      origin = source
      target = destination
      shape = shell
      start = nil
      sample(flight, from: source, to: destination, elapsed: 0)

      clock.start(in: destination, framesPerSecond: 120) { [weak self] timestamp in
        self?.tick(flight, at: timestamp)
      }
    }

    func stop() {
      clock.stop()
      target?.alpha = 1

      if let outline, target?.layer.mask === outline {
        target?.layer.mask = nil
      }

      outline = nil
      target = nil
      origin = nil

      shape?.removeFromSuperview()
      shape = nil
      start = nil
    }
  }

  // MARK: - Flight

  extension ComposerDrop {
    private func tick(_ flight: DropFlight, at timestamp: CFTimeInterval) {
      guard let source = origin, let destination = target, !destination.isHidden,
        destination.window != nil, !UIAccessibility.isReduceMotionEnabled
      else {
        stop()
        return
      }

      if start == nil {
        start = timestamp
      }

      let elapsed = timestamp - (start ?? timestamp)
      if elapsed >= flight.duration {
        stop()
      } else {
        sample(flight, from: source, to: destination, elapsed: elapsed)
      }
    }
  }

  // MARK: - Surface

  extension ComposerDrop {
    private func makeCard() -> UIView {
      let shell = UIView()
      shell.backgroundColor = .composerSurface
      shell.layer.borderWidth = 0.5
      shell.layer.borderColor = UIColor.separator.cgColor
      shell.layer.cornerCurve = .continuous

      shell.layer.shadowOpacity = Self.shadow
      shell.layer.shadowRadius = 7
      shell.layer.shadowOffset = CGSize(width: 0, height: 2)

      shell.isUserInteractionEnabled = false
      shell.accessibilityElementsHidden = true
      return shell
    }

    private func makeGlass(accent: UIColor) -> UIView {
      let shell: UIView
      if #available(iOS 26, macCatalyst 26, *), !UIAccessibility.isReduceTransparencyEnabled {
        shell = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
      } else {
        shell = UIView()
        shell.backgroundColor = .composerSurface
        shell.layer.borderWidth = 1
        shell.layer.borderColor = accent.withAlphaComponent(0.4).cgColor
      }

      shell.isUserInteractionEnabled = false
      shell.accessibilityElementsHidden = true
      shell.clipsToBounds = true
      shell.layer.cornerCurve = .continuous
      return shell
    }

    private func sample(
      _ flight: DropFlight,
      from source: UIView,
      to destination: UIView,
      elapsed: CFTimeInterval
    ) {
      guard let shape else {
        return
      }

      let sample = flight.sample(after: elapsed, source: source.frame, target: destination.frame)
      let radius = min(PanelMetrics.cornerRadius, min(sample.rect.width, sample.rect.height) / 2)

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      UIView.performWithoutAnimation {
        shape.frame = sample.rect
        shape.layer.cornerRadius = radius

        switch flight {
        case .card:
          openCard(destination, under: shape, sample: sample, radius: radius)
        case .enhancement:
          openControl(destination, under: shape, reveal: sample.reveal)
        }
      }
      CATransaction.commit()
    }

    private func openCard(
      _ card: UIView,
      under shell: UIView,
      sample: DropFlight.Sample,
      radius: CGFloat
    ) {
      // The card brings a shadow of its own.
      shell.layer.shadowOpacity = Self.shadow * Float(1 - sample.reveal)
      shell.layer.shadowPath = UIBezierPath(roundedRect: shell.bounds, cornerRadius: radius).cgPath
      card.alpha = sample.spread
      uncover(card, by: sample.rect, radius: radius, bloom: sample.reveal)
    }

    private func openControl(_ control: UIView, under shell: UIView, reveal: CGFloat) {
      control.alpha = reveal

      if let material = shell as? UIVisualEffectView {
        // Shrink away behind the actual control without compositing a translucent effect.
        material.isHidden = reveal > 0.92
      } else {
        shell.alpha = 1 - reveal
      }
    }

    /// The glow lives outside the card. Let it bloom only once the edges have arrived.
    private func uncover(_ card: UIView, by rect: CGRect, radius: CGFloat, bloom: CGFloat) {
      let mask = outline ?? CAShapeLayer()
      if outline == nil {
        mask.shadowOpacity = 1
        mask.shadowOffset = .zero
        outline = mask
        card.layer.mask = mask
      }

      let local = rect.offsetBy(dx: -card.frame.minX, dy: -card.frame.minY)

      mask.frame = card.bounds
      mask.path = CGPath(
        roundedRect: local,
        cornerWidth: radius,
        cornerHeight: radius,
        transform: nil
      )
      // Light has no outline of its own. Its mask softens as it spreads.
      let margin = bloom * (VoiceGlowView.margin + 6)
      mask.shadowRadius = margin / 3
      mask.shadowPath = CGPath(
        roundedRect: local.insetBy(dx: -margin, dy: -margin),
        cornerWidth: radius + margin,
        cornerHeight: radius + margin,
        transform: nil
      )
    }
  }
#endif
