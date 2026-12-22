#if canImport(UIKit)
  import UIKit

  extension ComposerSurface {
    func updateMotion(_ previous: ComposerState) {
      guard presented, bounds.width > 0 else {
        return
      }

      let moved = previous.showsRecorder != state.showsRecorder
      let stageChanged =
        previous.stage != state.stage && !(previous.showsPlayer && state.showsPlayer)
      let changed =
        stageChanged || previous.voice?.fragment != state.voice?.fragment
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
      let duration = moved ? 0.55 : 0.45
      let animator = UIViewPropertyAnimator(
        duration: duration,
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

  // MARK: - Control transitions

  extension ComposerSurface {
    private func prepareEntrance(_ previous: ComposerState) {
      if previous.stage == .preparing && state.stage == .recording
        && state.voice?.prefix.isEmpty == true
      {
        layoutIfNeeded()
        drop.rise(.card, from: actions.capture, into: bubble)
      }

      if state.canReturn && previous.showsPlayer {
        introduce(
          [actions.enhance, actions.restore, status],
          delay: previous.showsPicker ? 0.32 : 0.23
        )
      } else if previous.canReturn && state.showsPlayer {
        introduce(
          [actions.capture, actions.remove, actions.submit, actions.submitText, picker],
          delay: 0.25
        )
      } else if state.showsPlayer && !previous.showsPlayer {
        introduce([actions.play], delay: 0.08)
        introduce([actions.submit, actions.submitText, picker], delay: 0.22)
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
