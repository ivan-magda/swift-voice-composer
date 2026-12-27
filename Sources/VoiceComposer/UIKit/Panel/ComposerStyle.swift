#if canImport(UIKit)
  import UIKit

  extension UIColor {
    /// The field, the card and the recording capsule read as one material. A translucent sheet
    /// thins out system background colors, but the document must not show through the card.
    static let composerSurface = UIColor { traits in
      UIColor.secondarySystemGroupedBackground.resolvedColor(with: traits)
    }
  }

  extension CAAnimation {
    /// A control settles with one light overshoot.
    static func arrival(
      of keyPath: String,
      from value: CGFloat,
      after delay: TimeInterval
    )
      -> CAAnimation
    {
      let spring = CASpringAnimation(keyPath: keyPath)
      spring.fromValue = value
      spring.toValue = 1
      spring.stiffness = 330
      spring.damping = 23
      spring.duration = min(0.6, spring.settlingDuration)
      return spring.starting(after: delay)
    }

    static func appearance(
      after delay: TimeInterval = 0,
      duration: TimeInterval = 0.18
    ) -> CAAnimation {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = duration
      return fade.starting(after: delay)
    }

    /// Counts the delay from the moment the change reaches the screen. The first keyboard
    /// can hold the main thread longer than the delay itself.
    private func starting(after delay: TimeInterval) -> CAAnimation {
      guard delay > 0 else {
        return self
      }

      beginTime = delay
      fillMode = .backwards
      let group = CAAnimationGroup()
      group.animations = [self]
      group.duration = delay + duration
      return group
    }
  }

  extension UIView {
    /// Whether the panel around this control has already been seen. A panel that returns
    /// to the screen shows its state at once instead of replaying what it missed.
    var isPresentedInPanel: Bool {
      window != nil && (superview as? ComposerSurface)?.presented != false
    }
  }

  final class InsetLabel: UILabel {
    override func drawText(in rect: CGRect) {
      super.drawText(in: rect.insetBy(dx: 10, dy: 4))
    }

    /// The words without their background.
    func textBitmap() -> InkBitmap? {
      InkBitmap.render(bounds, scale: traitCollection.displayScale) { context in
        UIGraphicsPushContext(context)
        drawText(in: bounds)
        UIGraphicsPopContext()
      }
    }
  }
#endif
