#if os(macOS)
  import AppKit

  /// The feedback follows the specific button that the user chose. Completion
  /// reflects the result of the receiver, never the end of an animation.
  @MainActor
  final class SubmissionFeedback {
    weak var source: ComposerButton?
    /// Its symbol already flies on its own, so the departing copy goes without one.
    private(set) weak var launched: ComposerButton?
    private var rim: CAShapeLayer?
    private weak var departure: CALayer?

    func update(in surface: ComposerSurface, from previous: ComposerState) {
      launched = nil

      let state = surface.state
      if state.submission != nil {
        // A panel can also return to the screen while the app is still deciding.
        if rim == nil, let source {
          cancel()
          begin(on: source, tint: state.configuration.theme.mainColor)
        }

        return
      }

      guard previous.submission != nil else {
        return
      }

      rim?.removeFromSuperlayer()
      rim = nil
      guard let button = source else {
        return
      }

      source = nil
      guard surface.presented else {
        return
      }

      if state.notice == nil {
        finish(button, action: previous.configuration.submitAction, in: surface)
      } else {
        button.layer?.introduce(after: 0, scale: 0.86)
      }
    }

    func cancel() {
      rim?.removeFromSuperlayer()
      rim = nil
      departure?.removeFromSuperlayer()
      departure = nil
    }

    func align() {
      guard let rim, let source else {
        return
      }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      rim.frame = source.bounds

      // Two turns let the trail cross the start of the outline.
      let rect = rim.bounds.insetBy(dx: 2, dy: 2)
      let path = CGMutablePath()
      path.addRoundedRect(in: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2)
      path.addRoundedRect(in: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2)
      rim.path = path

      CATransaction.commit()
    }
  }

  // MARK: - Pending and accepted

  extension SubmissionFeedback {
    private func begin(on button: ComposerButton, tint: NSColor) {
      guard let parent = button.layer, !button.bounds.isEmpty else {
        return
      }

      let line = CAShapeLayer()
      line.strokeColor = tint.cgColor
      line.fillColor = nil
      line.lineWidth = 2
      line.lineCap = .round
      line.opacity = 0.9
      // Glass draws above the layers that are added to its button.
      line.zPosition = 1
      parent.addSublayer(line)
      rim = line
      align()

      guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
        return
      }

      line.add(orbit(), forKey: "pending")
      line.add(arrival(of: line), forKey: "arrival")
    }

    private func orbit() -> CAAnimation {
      let head = CABasicAnimation(keyPath: "strokeEnd")
      head.fromValue = 0.12
      head.toValue = 0.62

      let tail = CABasicAnimation(keyPath: "strokeStart")
      tail.fromValue = 0
      tail.toValue = 0.5

      let orbit = CAAnimationGroup()
      orbit.animations = [head, tail]
      orbit.duration = 1.25
      orbit.repeatCount = .infinity
      return orbit
    }

    private func arrival(of line: CALayer) -> CAAnimation {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = line.opacity
      fade.duration = 0.18
      fade.beginTime = line.convertTime(CACurrentMediaTime(), from: nil) + 0.12
      fade.fillMode = .backwards
      return fade
    }

    private func finish(
      _ button: ComposerButton,
      action: SubmitAction,
      in surface: ComposerSurface
    ) {
      guard let parent = surface.layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      else {
        return
      }

      let center = button.convert(
        NSPoint(x: button.bounds.midX, y: button.bounds.midY),
        to: surface
      )
      let shape = CAShapeLayer()
      shape.position = center
      shape.strokeColor = surface.state.configuration.theme.mainColor.cgColor
      shape.lineWidth = 2.5
      shape.lineCap = .round
      shape.lineJoin = .round
      shape.fillColor = nil
      shape.path = symbol(for: action)
      shape.opacity = 0
      // The button stands on the card, whose layer would cover the flight.
      shape.zPosition = 1

      CATransaction.begin()
      CATransaction.setCompletionBlock {
        shape.removeFromSuperlayer()
      }
      launched = button
      parent.addSublayer(shape)
      shape.add(
        flight(for: action, from: center, height: button.bounds.height),
        forKey: "accepted"
      )
      departure = shape
      CATransaction.commit()
    }

    private func flight(
      for action: SubmitAction,
      from center: NSPoint,
      height: CGFloat
    ) -> CAAnimation {
      let rise = CABasicAnimation(keyPath: "position.y")
      rise.fromValue = center.y - 4
      rise.toValue = center.y - height

      let fade = CAKeyframeAnimation(keyPath: "opacity")
      fade.values = [0, 1, 0.9, 0]
      fade.keyTimes = [0, 0.2, 0.52, 1]

      let scale = CABasicAnimation(keyPath: "transform.scale")
      scale.fromValue = 0.72
      scale.toValue = 1.1

      let group = CAAnimationGroup()
      group.animations = [rise, fade, scale]
      group.duration = action == .send ? 0.24 : 0.33
      return group
    }

    private func symbol(for action: SubmitAction) -> CGPath {
      let path = CGMutablePath()
      if action == .send {
        path.move(to: CGPoint(x: 0, y: 7))
        path.addLine(to: CGPoint(x: 0, y: -7))
        path.move(to: CGPoint(x: -6, y: -1))
        path.addLine(to: CGPoint(x: 0, y: -7))
        path.addLine(to: CGPoint(x: 6, y: -1))
      } else {
        path.move(to: CGPoint(x: -6, y: 0))
        path.addLine(to: CGPoint(x: -2, y: 4))
        path.addLine(to: CGPoint(x: 6, y: -5))
      }

      return path
    }
  }
#endif
