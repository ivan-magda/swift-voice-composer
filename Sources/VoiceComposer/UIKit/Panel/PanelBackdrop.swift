#if canImport(UIKit)
  import UIKit

  /// A wash between the document and the panel. As a view it joins the animations around it,
  /// such as the keyboard's, where a bare layer would jump to its final place.
  final class PanelBackdrop: UIView {
    override static var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
      (layer as? CAGradientLayer)?.locations = [0, 0.38, 1]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    func updateColors() {
      let background = UIColor.systemBackground.resolvedColor(with: traitCollection)
      let opacity: CGFloat = UIAccessibility.isReduceTransparencyEnabled ? 1 : 0.96
      (layer as? CAGradientLayer)?.colors = [
        background.withAlphaComponent(0).cgColor,
        background.withAlphaComponent(opacity).cgColor,
        background.cgColor,
      ]
    }
  }
#endif
