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
      copy.isEnabled = isEnabled
      return copy
    }

    override var isHighlighted: Bool {
      didSet {
        guard oldValue != isHighlighted, !respondsItself,
          !UIAccessibility.isReduceMotionEnabled
        else {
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

      let morph = state.stage == .recording || state.showsPlayer
      glyph.isHidden = !morph
      guard morph else {
        if state.stage == .idle {
          lastStage = .idle
        }
        return
      }

      let changing = lastStage == .recording || lastStage == .reviewing || lastStage == .finishing
      glyph.tintColor = state.showsPlayer ? .label : .white
      glyph.alpha = isEnabled ? 1 : 0.53
      glyph.showMicrophone(state.showsPlayer, animated: changing)
      lastStage = state.stage
    }
  }
#endif
