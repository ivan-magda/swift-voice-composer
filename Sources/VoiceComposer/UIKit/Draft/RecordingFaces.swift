#if canImport(UIKit)
  import UIKit

  // MARK: - Setup

  extension RecordingTrack {
    func configureWaveforms() {
      waveform.lineCap = .round
      elapsedWaveform.lineCap = .round
      playbackMask.backgroundColor = UIColor.black.cgColor
      elapsedWaveform.mask = playbackMask

      overview.addSublayer(waveform)
      overview.addSublayer(elapsedWaveform)
      overview.opacity = 0
      layer.addSublayer(live.layer)
      layer.addSublayer(overview)
    }

    func configureClocks() {
      playBubble.isUserInteractionEnabled = false
      playBubble.layer.cornerRadius = 15
      playBubble.layer.cornerCurve = .continuous
      playBubble.layer.borderWidth = 0.5
      playBubble.layer.borderColor = UIColor.white.withAlphaComponent(0.45).cgColor
      addSubview(playBubble)

      recordingLight.isUserInteractionEnabled = false
      recordingLight.backgroundColor = .systemRed
      recordingLight.layer.cornerRadius = 4.5
      recordingLight.layer.opacity = 0
      addSubview(recordingLight)

      for label in [clock, elapsed] {
        label.adjustsFontForContentSizeCategory = true
        label.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
          for: .monospacedDigitSystemFont(ofSize: 14, weight: .medium),
          maximumPointSize: 19
        )
        label.isAccessibilityElement = false
        addSubview(label)
      }

      clock.textColor = .white
      elapsed.textColor = .label
    }
  }

  // MARK: - Recording and playback faces

  extension RecordingTrack {
    /// The capsule is one object with two faces. Neither clock travels across the other.
    func exchangeFaces() {
      let animated = isPresentedInPanel && !UIAccessibility.isReduceMotionEnabled
      let background: UIColor = reviewing ? playerColor : .composerSurface
      UIView.animate(
        withDuration: animated ? 0.28 : 0.12,
        delay: 0,
        options: [.allowUserInteraction, .beginFromCurrentState]
      ) {
        self.backgroundColor = background
      }

      updateBorder()

      // The digits are gone before the narrowing capsule reaches them.
      turn(elapsed.layer, visible: !reviewing, animated: animated, leaving: 0.1)
      clock.isHidden = !reviewing

      plotDirty = true
      turn(live.layer, visible: !reviewing, animated: animated)
      turn(overview, visible: reviewing, animated: animated)

      guard animated else {
        if reviewing && isPresentedInPanel {
          // The badge must not wait on screen for the color of its capsule.
          playBubble.layer.add(.appearance(duration: 0.12), forKey: "appear")
          clock.layer.add(.appearance(duration: 0.12), forKey: "appear")
        }

        return
      }

      guard reviewing else {
        // Dark digits would be lost on the player's color while it is still leaving.
        for part in [elapsed, recordingLight] {
          part.layer.add(.appearance(after: 0.12), forKey: "appear")
        }

        return
      }

      overview.add(.arrival(of: "transform.scale.y", from: 0.3, after: 0.04), forKey: "unfold")
      for part in [clock, playBubble] {
        part.layer.add(.arrival(of: "transform.scale", from: 0.7, after: 0.06), forKey: "grow")
        part.layer.add(.appearance(after: 0.06), forKey: "appear")
      }
    }

    func updateLight(active: Bool) {
      let animated = isPresentedInPanel && !UIAccessibility.isReduceMotionEnabled
      turn(recordingLight.layer, visible: active, animated: animated)
      guard active, animated else {
        recordingLight.layer.removeAnimation(forKey: "blink")
        return
      }

      guard recordingLight.layer.animation(forKey: "blink") == nil else {
        return
      }

      let blink = CABasicAnimation(keyPath: "opacity")
      blink.fromValue = 1
      blink.toValue = 0.26
      blink.duration = 0.54
      blink.autoreverses = true
      blink.repeatCount = .infinity
      blink.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      recordingLight.layer.add(blink, forKey: "blink")
    }

    func updateBorder() {
      let outline: CGFloat = traitCollection.accessibilityContrast == .high ? 1.5 : 0.5
      layer.borderWidth = reviewing ? 0 : outline
      layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    private func turn(
      _ face: CALayer,
      visible: Bool,
      animated: Bool,
      leaving: TimeInterval = 0.14
    ) {
      let target: Float = visible ? 1 : 0
      guard face.opacity != target else {
        return
      }

      let previous = face.presentation()?.opacity ?? face.opacity

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      if let view = face.delegate as? UIView {
        // A translucent sheet restores the opacity of a label from its alpha.
        view.alpha = CGFloat(target)
      }

      face.opacity = target
      CATransaction.commit()

      // A very short take ends before its digits have finished arriving.
      face.removeAnimation(forKey: "appear")
      guard animated else {
        return
      }

      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = previous
      fade.toValue = target
      fade.duration = visible ? 0.24 : leaving
      face.add(fade, forKey: "face")
    }
  }
#endif
