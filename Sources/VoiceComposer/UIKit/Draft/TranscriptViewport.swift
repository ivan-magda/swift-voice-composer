#if canImport(UIKit)
  import UIKit

  /// Clips the text to the card while the card is still growing toward a new line.
  /// The text itself is laid out once, at its final size.
  final class TranscriptViewport: UIView {
    private let stage = UIView()
    private let fade = ScrollFade()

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

    func updateFade(for field: UITextView) {
      let above = field.contentOffset.y
      fade.update(
        layer,
        size: field.bounds.size,
        above: above,
        below: field.contentSize.height - field.bounds.height - above,
        edge: field.textContainerInset.left
      )
    }

    func slide(by distance: CGFloat) {
      ScrollFade.slide(stage.layer, by: distance)
    }
  }
#endif
