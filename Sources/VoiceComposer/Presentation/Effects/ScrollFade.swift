import QuartzCore

/// Half-visible lines at an edge tell the reader that the phrase continues.
@MainActor
final class ScrollFade {
  private let mask = CAGradientLayer()

  /// `above` and `below` are the hidden parts of the text. `edge` is its padding.
  func update(_ layer: CALayer, size: CGSize, above: CGFloat, below: CGFloat, edge: CGFloat) {
    guard above > 1 || below > 1, size.height > 0 else {
      layer.mask = nil
      return
    }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    mask.frame = CGRect(origin: .zero, size: size)
    mask.colors = [
      CGColor(gray: 0, alpha: above > 1 ? 0 : 1),
      CGColor(gray: 0, alpha: 1),
      CGColor(gray: 0, alpha: 1),
      CGColor(gray: 0, alpha: below > 1 ? 0 : 1),
    ]
    let inner = min(0.5, edge / size.height)
    mask.locations = [0.02, NSNumber(value: inner), NSNumber(value: 1 - inner), 0.98]
    layer.mask = mask
    CATransaction.commit()
  }

  /// The offset has already changed. Carry the lines from where they were read.
  static func slide(_ layer: CALayer, by distance: CGFloat) {
    let travel = CABasicAnimation(keyPath: "position.y")
    travel.fromValue = distance
    travel.toValue = 0
    travel.isAdditive = true
    travel.duration = 0.36
    travel.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.2, 0.15, 1)
    layer.add(travel, forKey: nil)
  }
}
