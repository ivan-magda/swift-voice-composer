#if canImport(UIKit)
  import UIKit

  /// Separate glyph motion from hit testing. The button's position never follows a press.
  class PanelButton: UIButton {
    override var isHighlighted: Bool {
      didSet {
        guard oldValue != isHighlighted, !UIAccessibility.isReduceMotionEnabled else {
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
      glyph.tintColor = state.showsPlayer ? tintColor : .white
      glyph.alpha = isEnabled ? 1 : 0.53
      glyph.showMicrophone(state.showsPlayer, animated: changing)
      lastStage = state.stage
    }
  }
#endif
