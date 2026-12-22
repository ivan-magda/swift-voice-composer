#if canImport(UIKit)
  import UIKit

  extension ComposerSurface {
    func updateMotion(_ previous: ComposerState, transition: PanelTransition) {
      guard presented, bounds.width > 0 else {
        return
      }

      let moved = previous.showsRecorder != state.showsRecorder
      let stageChanged =
        previous.stage != state.stage && !(previous.showsPlayer && state.showsPlayer)
      let changed =
        stageChanged || previous.voice?.fragment != state.voice?.fragment
        || previous.editor.reveal?.id != state.editor.reveal?.id
        || transition.changesControls(in: self)
      guard changed else {
        return
      }

      if let movement, movement.state == .active {
        movement.stopAnimation(false)
        movement.finishAnimation(at: .current)
      }
      movement = nil

      if UIAccessibility.isReduceMotionEnabled {
        guard stageChanged || transition.changesControls(in: self) else {
          return
        }

        let options: UIView.AnimationOptions = [.transitionCrossDissolve, .allowUserInteraction]
        UIView.transition(with: self, duration: 0.12, options: options) {
          self.setNeedsLayout()
          self.layoutIfNeeded()
        }
        return
      }

      transition.prepare(self, from: previous)
      let animator = UIViewPropertyAnimator(
        duration: moved ? 0.55 : 0.45,
        controlPoint1: CGPoint(x: 0.25, y: 0.2),
        controlPoint2: CGPoint(x: 0.15, y: 1)
      ) { [weak self] in
        guard let self else { return }
        self.setNeedsLayout()
        self.layoutIfNeeded()
      }
      movement = animator
      animator.startAnimation()
    }
  }
#endif
