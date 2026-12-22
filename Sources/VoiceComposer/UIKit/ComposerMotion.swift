#if canImport(UIKit)
  import UIKit

  extension ComposerSurface {
    func updateMotion(_ previous: ComposerState) {
      guard presented, bounds.width > 0 else {
        return
      }

      let moved = previous.showsRecorder != state.showsRecorder
      let changed =
        previous.stage != state.stage || previous.voice?.fragment != state.voice?.fragment
        || previous.editor.reveal?.id != state.editor.reveal?.id
      guard changed else {
        return
      }

      if let movement, movement.state == .active {
        movement.stopAnimation(false)
        movement.finishAnimation(at: .current)
        setNeedsLayout()
      }
      movement = nil

      if UIAccessibility.isReduceMotionEnabled {
        UIView.transition(with: bubble, duration: 0.12, options: .transitionCrossDissolve) {
          self.layoutIfNeeded()
        }
        return
      }

      prepareEntrance(previous)
      let duration = moved ? 0.55 : 0.36
      let animator = UIViewPropertyAnimator(
        duration: duration,
        controlPoint1: CGPoint(x: 0.25, y: 0.2),
        controlPoint2: CGPoint(x: 0.15, y: 1)
      ) { [weak self] in
        guard let self else { return }
        self.bubble.transform = .identity
        self.bubble.alpha = 1
        self.setNeedsLayout()
        self.layoutIfNeeded()
      }
      movement = animator
      animator.startAnimation()
    }

  }

  // MARK: - Control transitions

  extension ComposerSurface {
    private func prepareEntrance(_ previous: ComposerState) {
      if previous.stage == .preparing && state.stage == .recording
        && state.voice?.prefix.isEmpty == true
      {
        layoutIfNeeded()
        let offset = CGPoint(
          x: actions.capture.center.x - bubble.center.x,
          y: actions.capture.center.y - bubble.center.y
        )
        bubble.transform = CGAffineTransform(translationX: offset.x, y: offset.y).scaledBy(
          x: 0.1,
          y: 0.45
        )
        bubble.alpha = 0
      }

      if state.canReturn && previous.showsPlayer {
        introduce([actions.enhance, actions.restore, status], delay: 0.20)
      } else if previous.canReturn && state.showsPlayer {
        introduce([track, actions.play, actions.remove, actions.submitText, picker], delay: 0.17)
      } else if state.showsPlayer && !previous.showsPlayer {
        introduce([actions.submit, actions.submitText, picker, actions.play], delay: 0.08)
      }

    }

    private func introduce(_ controls: [UIView], delay: TimeInterval) {
      for control in controls where !control.isHidden {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = control.layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        fade.duration = 0.16
        fade.fillMode = .backwards
        control.layer.add(fade, forKey: "composerEntrance")
      }
    }
  }
#endif
