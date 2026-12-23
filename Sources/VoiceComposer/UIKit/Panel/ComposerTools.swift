#if canImport(UIKit)
  import UIKit

  private typealias Metrics = PanelMetrics

  // MARK: - Secondary actions

  extension ComposerSurface {
    func layoutBackdrop(above top: CGFloat) {
      let views = [
        status, actions.enhance, actions.restore, actions.review, actions.undoEnhancement,
      ]
      let edge = views.filter { !$0.isHidden }.reduce(top) { min($0, $1.frame.minY) }

      let bottom = bounds.height + marginBelow
      let reserved = bounds.height - (owner?.intrinsicContentSize.height ?? 0)

      // The document may rest right above the bar. Only a card that covers it needs a wash.
      let height = bottom - edge + (edge < reserved ? 64 : 12)
      let frame = CGRect(x: 0, y: bottom - height, width: bounds.width, height: height)

      let settled = backdrop.frame.width == frame.width && backdrop.frame.maxY == frame.maxY
      backdrop.updateColors()

      guard settled, UIView.inheritedAnimationDuration == 0,
        !UIAccessibility.isReduceMotionEnabled
      else {
        backdrop.frame = frame
        return
      }

      UIView.animate(withDuration: 0.3) {
        self.backdrop.frame = frame
      }
    }

    /// The strip under a panel that rests on the bottom safe area. The document would show
    /// through it. Under the keyboard or the host's own content there is nothing to cover.
    /// A sheet can float above the edge of the window, so its own safe area counts first.
    private var marginBelow: CGFloat {
      let largest = window?.safeAreaInsets.bottom ?? 0
      var ancestor = superview
      while let host = ancestor {
        let inset = host.safeAreaInsets.bottom
        let edge = convert(CGPoint(x: 0, y: bounds.maxY), to: host).y
        let margin = host.bounds.maxY - edge
        if inset > 0 && inset <= largest && (0...inset + 0.5).contains(margin) {
          return margin
        }

        ancestor = host.superview
      }

      return 0
    }

    func layoutUtilities(above top: CGFloat, bounds: CGRect) {
      let edge = layoutTools(above: top - 6, in: bounds)
      layoutStatus(above: edge, in: bounds)
    }

    /// Returns the edge where the status may start.
    private func layoutTools(above bottom: CGFloat, in bounds: CGRect) -> CGFloat {
      let gap = Metrics.toolGap
      let buttons = [actions.enhance, actions.restore, actions.undoEnhancement, actions.review]
        .filter { !$0.isHidden }
      let widths = buttons.map { button in
        min(bounds.width, max(44, button.intrinsicContentSize.width + 12))
      }

      // The first row in reading order is the highest one.
      var cursor = bottom
      for line in Metrics.rows(of: widths, in: bounds.width, gap: gap).reversed() {
        var leading = bounds.minX
        cursor -= 44

        for index in line {
          buttons[index].frame = CGRect(x: leading, y: cursor, width: widths[index], height: 44)
          leading += widths[index] + gap
        }

        cursor -= gap
      }

      return cursor
    }

    private func layoutStatus(above bottom: CGFloat, in bounds: CGRect) {
      guard let text = status.text, !text.isEmpty else {
        return
      }

      let size = status.sizeThatFits(
        CGSize(width: max(1, bounds.width - 20), height: .greatestFiniteMagnitude)
      )
      let height = max(26, ceil(size.height) + 8)
      status.frame = CGRect(
        x: bounds.minX,
        y: bottom - height,
        width: min(bounds.width, ceil(size.width) + 22),
        height: height
      )
    }
  }
#endif
