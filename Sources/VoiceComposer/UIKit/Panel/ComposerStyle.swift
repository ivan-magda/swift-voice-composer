#if canImport(UIKit)
  import UIKit

  extension UIColor {
    /// The field, the card and the recording capsule read as one material.
    static let composerSurface = UIColor.secondarySystemGroupedBackground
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
      spring.beginTime = CACurrentMediaTime() + delay
      spring.fillMode = .backwards
      return spring
    }

    static func appearance(
      after delay: TimeInterval = 0,
      duration: TimeInterval = 0.18
    ) -> CAAnimation {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = duration
      fade.beginTime = CACurrentMediaTime() + delay
      fade.fillMode = .backwards
      return fade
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
  }
#endif
