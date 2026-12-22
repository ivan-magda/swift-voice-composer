#if canImport(UIKit)
  import UIKit

  /// Only the shell stretches during lift-off. TextKit lays out the words once, at full width.
  @MainActor
  final class ComposerDrop {
    private let clock = ComposerDisplayLink()
    private weak var target: UIView?
    private weak var origin: UIView?
    private var shape: UIView?
    private var start: CFTimeInterval?

    func rise(_ flight: DropFlight, from source: UIView, into destination: UIView) {
      stop()
      guard let parent = destination.superview, destination.window != nil,
        !destination.isHidden, !destination.bounds.isEmpty, !UIAccessibility.isReduceMotionEnabled
      else {
        return
      }

      let shell = makeShell(for: flight, accent: destination.tintColor)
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

    func stop() {
      clock.stop()
      target?.alpha = 1
      target = nil
      origin = nil
      shape?.removeFromSuperview()
      shape = nil
      start = nil
    }
  }

  // MARK: - Surface

  extension ComposerDrop {
    private func makeShell(for flight: DropFlight, accent: UIColor) -> UIView {
      let shell: UIView
      if #available(iOS 26, macCatalyst 26, *), !UIAccessibility.isReduceTransparencyEnabled {
        let glass = UIGlassEffect(style: .regular)
        glass.tintColor = accent.withAlphaComponent(flight == .card ? 0.09 : 0.14)
        shell = UIVisualEffectView(effect: glass)
      } else {
        shell = UIView()
        shell.backgroundColor = .secondarySystemGroupedBackground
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

      let sample = flight.sample(
        after: elapsed,
        source: source.frame,
        target: destination.frame
      )
      UIView.performWithoutAnimation {
        shape.frame = sample.rect
        shape.layer.cornerRadius = min(23, min(sample.rect.width, sample.rect.height) / 2)
        destination.alpha = sample.reveal
        if let material = shape as? UIVisualEffectView {
          // Shrink away behind the actual control without compositing a translucent effect.
          material.isHidden = sample.reveal > 0.92
        } else {
          shape.alpha = 1 - sample.reveal
        }
      }
    }
  }
#endif
