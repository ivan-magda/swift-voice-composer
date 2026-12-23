#if canImport(UIKit)
  import UIKit

  private typealias Metrics = PanelMetrics

  extension ComposerSurface {
    func arrange() {
      let area = CGRect(
        x: max(Metrics.sideInset, (bounds.width - Metrics.maximumWidth) / 2),
        y: 0,
        width: min(Metrics.maximumWidth, max(0, bounds.width - 2 * Metrics.sideInset)),
        height: max(0, bounds.height - Metrics.bottomInset)
      )

      let row = CGRect(
        x: area.minX,
        y: area.maxY - Metrics.control,
        width: area.width,
        height: Metrics.control
      )

      let top: CGFloat
      if state.showsRecorder {
        top = layoutVoice(in: row)
      } else {
        top = layoutEditor(in: row)
      }

      layoutUtilities(above: top, bounds: area)
      if !isMeasuring {
        layoutBackdrop(above: top)
      }

      bubble.layer.borderWidth = UIAccessibility.isDarkerSystemColorsEnabled ? 1.5 : 0.5
      bubble.layer.borderColor = UIColor.separator.cgColor
      outlineShadow()
    }

    /// UIKit animates the card but not its shadow's outline.
    private func outlineShadow() {
      func outline(of rect: CGRect) -> CGPath {
        UIBezierPath(roundedRect: rect, cornerRadius: Metrics.cornerRadius).cgPath
      }

      let layer = bubble.layer
      layer.shadowPath = outline(of: bubble.bounds)
      guard let resize = layer.animation(forKey: "bounds.size"), let visible = layer.presentation()
      else {
        return
      }

      let travel = CABasicAnimation(keyPath: "shadowPath")
      travel.fromValue = outline(of: visible.bounds)
      travel.duration = resize.duration
      travel.timingFunction = resize.timingFunction
      layer.add(travel, forKey: "shadowPath")
    }
  }

  // MARK: - Composition

  extension ComposerSurface {
    private func layoutVoice(in row: CGRect) -> CGFloat {
      owner?.leadingView?.isHidden = true
      owner?.trailingView?.isHidden = true

      let direct = state.usesDirectActions

      let gap = Metrics.gap
      let actionWidth = direct ? directActionWidth : Metrics.action
      let separate = direct && separatesActions(in: row)
      let inline = direct && !separate
      let stacked = state.showsPlayer && !inline
      let trackY = stacked ? row.minY - Metrics.row : row.minY

      // Keep the pause location free of confirmation actions, even on an immediate stop.
      let capture = CGRect(
        x: row.maxX - Metrics.action,
        y: row.minY,
        width: Metrics.action,
        height: row.height
      )
      let action = CGRect(
        x: capture.minX - actionWidth - gap,
        y: row.minY,
        width: actionWidth,
        height: row.height
      )
      let single = CGRect(
        x: row.minX,
        y: row.minY,
        width: max(1, capture.minX - gap - row.minX),
        height: row.height
      )

      actions.capture.frame = capture
      actions.submit.frame = stacked && !state.showsPicker ? single : action

      picker.frame = CGRect(
        x: row.minX,
        y: row.midY - 16,
        width: max(1, action.minX - row.minX - gap),
        height: 32
      )

      let remove = CGRect(x: row.minX, y: trackY, width: 44, height: row.height)
      actions.remove.frame = remove

      let start = actions.remove.isHidden ? row.minX : remove.maxX + Metrics.toolGap
      let end = stacked ? row.maxX : capture.minX - gap
      let trackEnd = inline && state.showsPlayer ? action.minX - gap : end
      placeTrack(
        CGRect(x: start, y: trackY, width: max(0, trackEnd - start), height: row.height)
      )

      owner?.resize(to: stacked ? Metrics.bar + Metrics.row : Metrics.bar)
      guard !bubble.isHidden else {
        return trackY
      }

      return layoutCard(in: row, above: trackY, inline: inline, single: single)
    }

    private func placeTrack(_ frame: CGRect) {
      let origin = track.frame.origin
      track.frame = frame
      UIView.performWithoutAnimation {
        // The digits take their final place in the capsule at once, and so does the glyph.
        actions.play.frame = track.playArea.offsetBy(dx: origin.x, dy: origin.y)
      }

      actions.play.frame = track.playArea.offsetBy(dx: frame.minX, dy: frame.minY)
    }

    private func layoutCard(
      in row: CGRect,
      above track: CGFloat,
      inline: Bool,
      single: CGRect
    ) -> CGFloat {
      // Direct actions sit inside the card, so its edge matches the row below.
      let action = directActionWidth
      let separate = state.usesDirectActions && !inline
      let width = max(60, inline ? row.width : single.width)
      setTextInset(inline ? action + 12 : nil)

      let height = textHeight(width: width)
      let bottom = track - Metrics.gap - (separate && state.showsPlayer ? Metrics.row : 0)
      let rect = CGRect(x: row.minX, y: bottom - height, width: width, height: height)

      setBubble(rect)

      if separate {
        actions.submitText.frame = single.offsetBy(dx: 0, dy: -2 * Metrics.row)
      } else {
        actions.submitText.frame = CGRect(
          x: rect.maxX - action - 4,
          y: rect.maxY - row.height + 4,
          width: action,
          height: row.height - 8
        )
      }

      return rect.minY
    }

    private func layoutEditor(in row: CGRect) -> CGFloat {
      let showAccessories = state.voice == nil && state.mode != .audioOnly
      let leading = accessory(owner?.leadingView, show: showAccessories, in: row)
      let trailing = accessory(owner?.trailingView, show: showAccessories, in: row)
      let start = row.minX + leading

      owner?.leadingView?.frame = CGRect(
        x: row.minX,
        y: row.minY,
        width: max(0, leading - Metrics.accessoryGap),
        height: row.height
      )

      let action = row.maxX - Metrics.action
      owner?.trailingView?.frame = CGRect(
        x: action - trailing,
        y: row.minY,
        width: max(0, trailing - Metrics.accessoryGap),
        height: row.height
      )

      // The same words keep their line breaks. Improved ones get the whole field.
      let improved = state.editor.reveal != nil || state.editor.beforeEnhancement != nil
      let keepsColumn =
        state.voice != nil && !improved && state.usesDirectActions && !separatesActions(in: row)
      let width = max(60, action - Metrics.gap - trailing - start)
      setTextInset(keepsColumn ? directActionWidth + 12 - Metrics.action - Metrics.gap : nil)

      let height = textHeight(width: width)
      let rect = CGRect(x: start, y: row.maxY - height, width: width, height: height)

      actions.submit.frame = CGRect(
        x: action,
        y: row.minY,
        width: Metrics.action,
        height: row.height
      )
      actions.capture.frame = state.mode == .audioOnly ? row : actions.submit.frame

      setBubble(rect)
      owner?.resize(to: height + 2 * Metrics.bottomInset)
      return rect.minY
    }

    private var directActionWidth: CGFloat {
      max(92, PanelButtons.width(of: [ComposerLabel.text.title, ComposerLabel.audio.title]))
    }

    private func separatesActions(in row: CGRect) -> Bool {
      traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        || row.width - directActionWidth < 244
    }

    private func textHeight(width: CGFloat) -> CGFloat {
      let fit = field.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
      let line = lineHeight
      let insets = field.textContainerInset.top + field.textContainerInset.bottom
      let height = min(line * 4 + insets, bounds.height * 0.4)
      let shortest = max(Metrics.control, ceil(line + insets))
      return max(shortest, min(max(revealHeight, ceil(fit.height)), ceil(height)))
    }

    /// TextKit adds the font's leading to every line, except where the font asks for less.
    private var lineHeight: CGFloat {
      field.font.map { $0.lineHeight + max(0, $0.leading) } ?? 22
    }

    private func setTextInset(_ trailing: CGFloat?) {
      // One line of any text size sits in the middle of the field, like the placeholder.
      let vertical = max(12, floor((Metrics.control - lineHeight) / 2))
      var inset = field.textContainerInset
      inset.top = vertical
      inset.bottom = vertical
      inset.right = trailing ?? inset.left
      if field.textContainerInset != inset {
        field.textContainerInset = inset
      }
    }

    private func setBubble(_ rect: CGRect) {
      bubble.bounds.size = rect.size
      bubble.center = CGPoint(x: rect.midX, y: rect.midY)

      glow.frame = bubble.bounds.insetBy(dx: -VoiceGlowView.margin, dy: -VoiceGlowView.margin)
      glow.radius = bubble.layer.cornerRadius

      viewport.frame = bubble.bounds
      UIView.performWithoutAnimation {
        field.frame = bubble.bounds
        placeholder.frame = bubble.bounds.insetBy(dx: field.textContainerInset.left, dy: 0)
      }

      if state.showsRecorder && !field.isDragging && !field.isDecelerating {
        let distance = field.followTailIfNeeded()
        if distance > 0 && field.animatesInk {
          viewport.slide(by: distance)
        }
      }

      viewport.updateFade(for: field)
    }

    private func accessory(_ view: UIView?, show: Bool, in row: CGRect) -> CGFloat {
      view?.isHidden = !show
      guard show, let view else {
        return 0
      }

      // Stacks and SwiftUI content have no intrinsic size, only a fitting one.
      let content = view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
      let count = [owner?.leadingView, owner?.trailingView].compactMap { $0 }.count
      return Metrics.accessoryWidth(for: content, in: row.width, count: count)
        + Metrics.accessoryGap
    }
  }

  // MARK: - Secondary actions

  extension ComposerSurface {
    private func layoutBackdrop(above top: CGFloat) {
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

    private func layoutUtilities(above top: CGFloat, bounds: CGRect) {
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
