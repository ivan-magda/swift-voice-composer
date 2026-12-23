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

      stopMovement()
      if UIAccessibility.isReduceMotionEnabled {
        guard stageChanged || transition.changesControls(in: self) else {
          return
        }

        // A cross-dissolve of the whole panel would flatten glass into white shapes.
        transition.settle(self)
        return
      }

      transition.prepare(self, from: previous)
      let animator = UIViewPropertyAnimator(
        duration: moved ? 0.55 : 0.45,
        controlPoint1: CGPoint(x: 0.25, y: 0.2),
        controlPoint2: CGPoint(x: 0.15, y: 1)
      ) { [weak self] in
        guard let self else {
          return
        }

        self.setNeedsLayout()
        self.layoutIfNeeded()
      }
      movement = animator
      animator.startAnimation()
    }

    /// Leaves every control where it is on screen, ready for the next movement.
    private func stopMovement() {
      if let movement, movement.state == .active {
        movement.stopAnimation(false)
        movement.finishAnimation(at: .current)
      }
      movement = nil
    }

    func settle() {
      setNeedsLayout()
      layoutIfNeeded()

      // A button that was sized inside a transition keeps the title it had room for before.
      for case let button as PanelButton in subviews {
        button.setNeedsLayout()
        button.layoutIfNeeded()
      }
    }
  }

  // MARK: - Bottom edge

  struct KeyboardTiming {
    let duration: TimeInterval
    let curve: UInt
  }

  extension ComposerSurface {
    func observeKeyboard() {
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(keyboardWillHide(_:)),
        name: UIResponder.keyboardWillHideNotification,
        object: nil
      )
    }

    /// Measuring the next arrangement also lays out the host, which would then jump to its
    /// final place. It has to start moving with the keyboard first.
    func dismissKeyboard() {
      // Stopping later would write back places from before the bottom edge moved.
      stopMovement()
      keyboardTiming = nil
      field.resignFirstResponder()
      guard let keyboardTiming, let superview else {
        return
      }

      let curve = UIView.AnimationOptions(rawValue: keyboardTiming.curve << 16)
      UIView.animate(withDuration: keyboardTiming.duration, delay: 0, options: curve) {
        superview.layoutIfNeeded()
      }
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
      let details = notification.userInfo
      guard let duration = details?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double,
        let curve = details?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt
      else {
        return
      }

      keyboardTiming = KeyboardTiming(duration: duration, curve: curve)
    }

    /// Finds the next arrangement. Whatever moves on the way waits for the animated pass.
    func measure() {
      // The keyboard should slide in with that pass too.
      let focuses = focusAfterLayout
      focusAfterLayout = false
      isMeasuring = true
      UIView.performWithoutAnimation {
        setNeedsLayout()
        layoutIfNeeded()
      }
      isMeasuring = false
      focusAfterLayout = focuses
    }

    /// The panel stands on the bottom edge, which the keyboard moves. It travels there in one
    /// piece, so a control that appears or leaves on the way never parts from the others.
    func followBottomEdge() {
      let distance = bounds.height - standingHeight
      standingHeight = bounds.height
      guard presented, distance != 0 || bounds.origin.y != 0 else {
        return
      }

      UIView.performWithoutAnimation {
        for view in subviews {
          view.center.y += distance
        }
        bounds.origin.y += distance
      }

      if !isMeasuring {
        bounds.origin.y = 0
      }
    }
  }
#endif
