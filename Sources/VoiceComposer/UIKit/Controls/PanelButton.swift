#if canImport(UIKit)
  import UIKit

  /// Separate glyph motion from hit testing. The button's position never follows a press.
  class PanelButton: UIButton {
    /// Interactive glass already lifts under the finger.
    private var respondsItself: Bool {
      if #available(iOS 26, macCatalyst 26, *) {
        return !UIAccessibility.isReduceTransparencyEnabled
      }

      return false
    }

    /// The button as it looked before it became available or stopped being so.
    private weak var veil: UIView?

    /// The app is deciding about this button's result. It keeps its color but takes no taps.
    var isPending = false {
      didSet {
        isUserInteractionEnabled = !isPending
      }
    }

    override var accessibilityTraits: UIAccessibilityTraits {
      get { isPending ? super.accessibilityTraits.union(.notEnabled) : super.accessibilityTraits }
      set { super.accessibilityTraits = newValue }
    }

    override var isEnabled: Bool {
      didSet {
        if oldValue != isEnabled {
          let past = departingCopy()
          (past as? UIButton)?.isEnabled = oldValue
          dissolve(past)
        }
      }
    }

    override var isHighlighted: Bool {
      didSet {
        if oldValue != isHighlighted {
          respondToPress()
        }
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      // Pressed glass crossfades its label and leaves the previous title beside the new one.
      titleLabel?.layer.removeAnimation(forKey: kCATransition)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      let horizontal = min(0, (bounds.width - 44) / 2)
      let vertical = min(0, (bounds.height - 44) / 2)
      return bounds.insetBy(dx: horizontal, dy: vertical).contains(point)
    }

    /// Looks the same for the length of a fade, but has no action and no identity.
    func departingCopy() -> UIView {
      let copy = UIButton(configuration: configuration ?? .plain())
      copy.frame = bounds
      copy.tintColor = tintColor
      // A button that has just been dimmed still looks bright.
      copy.isEnabled = veil == nil ? isEnabled : !isEnabled
      return copy
    }

    /// Drops what still fades inside the button when it turns into another control at once.
    func finishExchange() {
      veil?.removeFromSuperview()
      imageView?.layer.removeAnimation(forKey: "composerSymbol")
      // Core Animation files every transition under this key.
      imageView?.layer.removeAnimation(forKey: kCATransition)
      titleLabel?.layer.removeAnimation(forKey: "composerTitle")
    }

    /// The new look applies at once under a fading copy of the previous one.
    func dissolve(_ past: UIView) {
      veil?.removeFromSuperview()
      guard isPresentedInPanel, !isHidden, !UIAccessibility.isReduceMotionEnabled else {
        return
      }

      past.isUserInteractionEnabled = false
      past.accessibilityElementsHidden = true

      UIView.performWithoutAnimation {
        addSubview(past)
        past.layoutIfNeeded()
      }

      veil = past

      UIView.animate(
        withDuration: 0.2,
        delay: 0,
        options: [.curveEaseInOut, .allowUserInteraction]
      ) {
        past.alpha = 0
      } completion: { _ in
        past.removeFromSuperview()
      }
    }
  }

  // MARK: - Press response

  extension PanelButton {
    private func respondToPress() {
      guard !respondsItself, !UIAccessibility.isReduceMotionEnabled else {
        return
      }

      let start = layer.presentation()?.transform.m11 ?? (isHighlighted ? 1 : 0.91)
      let spring = CASpringAnimation(keyPath: "transform.scale")
      spring.fromValue = start
      spring.toValue = isHighlighted ? 0.91 : 1
      spring.stiffness = isHighlighted ? 640 : 440
      spring.damping = isHighlighted ? 46 : 22
      spring.duration = min(0.38, spring.settlingDuration)
      spring.fillMode = .forwards
      spring.isRemovedOnCompletion = !isHighlighted
      layer.add(spring, forKey: "press")
    }
  }

  final class CaptureButton: PanelButton {
    private let glyph = CaptureGlyph(frame: .zero)
    private var lastStage = VoiceComposerPhase.idle

    override func layoutSubviews() {
      super.layoutSubviews()
      glyph.frame = bounds
    }

    override func departingCopy() -> UIView {
      let copy = super.departingCopy()
      guard !glyph.isHidden else {
        return copy
      }

      let picture = CaptureGlyph(frame: bounds)
      picture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      picture.tintColor = glyph.tintColor
      picture.alpha = glyph.alpha
      picture.showMicrophone(lastStage != .recording, animated: false)
      copy.addSubview(picture)
      return copy
    }

    func updateGlyph(_ state: ComposerState) {
      if glyph.superview == nil {
        addSubview(glyph)
      }

      let microphone = state.captureOffer == .resume
      let morph = microphone || state.captureOffer == .pause
      glyph.isHidden = !morph

      guard morph else {
        if state.stage == .idle {
          lastStage = .idle
        }

        return
      }

      if lastStage == .recording && state.showsPlayer {
        coolDown()
      }

      let changing = lastStage == .recording || lastStage == .reviewing || lastStage == .finishing
      glyph.tintColor = .label
      glyph.alpha = isEnabled ? 1 : 0.53

      glyph.showMicrophone(microphone, animated: changing && isPresentedInPanel)
      if state.stage != .preparing {
        lastStage = state.stage
      }
    }
  }

  // MARK: - Cooling

  extension CaptureButton {
    /// The new style applies at once. The recording red cools down over it, below the glyph.
    /// Pressed glass is larger than the button by an unknown amount, so the red has no hard edge.
    private func coolDown() {
      guard isPresentedInPanel, !UIAccessibility.isReduceMotionEnabled else {
        return
      }

      let red = UIColor.systemRed.resolvedColor(with: traitCollection)
      let heat = CAGradientLayer()
      heat.type = .radial
      heat.colors = [red.cgColor, red.cgColor, red.withAlphaComponent(0).cgColor]
      heat.locations = [0, 0.8, 1]
      heat.startPoint = CGPoint(x: 0.5, y: 0.5)
      heat.endPoint = CGPoint(x: 1, y: 1)
      heat.frame = bounds.insetBy(dx: -bounds.width / 8, dy: -bounds.height / 8)
      heat.opacity = 0
      layer.insertSublayer(heat, below: glyph.layer)

      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 1
      fade.toValue = 0
      fade.duration = 0.24
      fade.timingFunction = CAMediaTimingFunction(name: .easeOut)

      CATransaction.begin()
      CATransaction.setCompletionBlock { [weak heat] in
        heat?.removeFromSuperlayer()
      }

      heat.add(fade, forKey: "coolDown")
      CATransaction.commit()
    }
  }
#endif
