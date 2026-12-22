#if canImport(UIKit)
  import UIKit

  /// Clips the text to the card while the card is still growing toward a new line.
  /// The text itself is laid out once, at its final size.
  final class TranscriptViewport: UIView {
    private static let edge: CGFloat = 15
    private let stage = UIView()
    private let fade = CAGradientLayer()

    init(field: UIView) {
      super.init(frame: .zero)
      clipsToBounds = true
      layer.cornerCurve = .continuous
      layer.cornerRadius = PanelMetrics.cornerRadius
      stage.addSubview(field)
      addSubview(stage)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(field:)")
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      // Touches and VoiceOver reach the text through this container.
      stage.frame = bounds
    }

    /// Half-visible lines at an edge tell the reader that the phrase continues.
    func updateFade(for field: UIScrollView) {
      let above = field.contentOffset.y
      let below = field.contentSize.height - field.bounds.height - above
      let size = field.bounds.size
      guard above > 1 || below > 1, size.height > 0 else {
        layer.mask = nil
        return
      }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      fade.frame = CGRect(origin: .zero, size: size)
      fade.colors = [
        CGColor(gray: 0, alpha: above > 1 ? 0 : 1),
        CGColor(gray: 0, alpha: 1),
        CGColor(gray: 0, alpha: 1),
        CGColor(gray: 0, alpha: below > 1 ? 0 : 1),
      ]
      let edge = Self.edge / size.height
      fade.locations = [0.02, NSNumber(value: edge), NSNumber(value: 1 - edge), 0.98]
      layer.mask = fade
      CATransaction.commit()
    }

    /// The offset has already changed. Carry the lines from where they were read.
    func slide(by distance: CGFloat) {
      let travel = CABasicAnimation(keyPath: "position.y")
      travel.fromValue = distance
      travel.toValue = 0
      travel.isAdditive = true
      travel.duration = 0.36
      travel.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.2, 0.15, 1)
      stage.layer.add(travel, forKey: nil)
    }
  }
#endif
