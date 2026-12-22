#if canImport(UIKit)
  import UIKit

  extension ComposerSurface {
    func arrange() {
      let area = CGRect(
        x: max(12, (bounds.width - 680) / 2),
        y: bounds.minY,
        width: min(680, max(0, bounds.width - 24)),
        height: max(0, bounds.height - 8)
      )

      let row = CGRect(x: area.minX, y: area.maxY - 46, width: area.width, height: 46)
      let top: CGFloat
      if state.showsRecorder {
        top = layoutVoice(in: row)
      } else {
        top = layoutEditor(in: row)
      }

      layoutUtilities(above: top, bounds: area)
      layoutBackdrop(above: top)
      bubble.layer.borderWidth = UIAccessibility.isDarkerSystemColorsEnabled ? 1.5 : 0.5
      bubble.layer.borderColor = UIColor.separator.cgColor
      bubble.layer.shadowPath = UIBezierPath(roundedRect: bubble.bounds, cornerRadius: 23).cgPath
    }
  }

  // MARK: - Composition

  extension ComposerSurface {
    private func layoutVoice(in row: CGRect) -> CGFloat {
      owner?.leadingView?.isHidden = true
      owner?.trailingView?.isHidden = true

      let direct = state.usesDirectActions
      let gap: CGFloat = 8
      let actionWidth = direct ? directActionWidth : 46
      let separate = direct && separatesActions(in: row)
      let inline = direct && !separate
      let stacked = state.showsPlayer && !inline
      let trackY = stacked ? row.minY - 54 : row.minY
      // Keep the pause location free of confirmation actions, even on an immediate stop.
      let capture = CGRect(x: row.maxX - 46, y: row.minY, width: 46, height: 46)
      let action = CGRect(
        x: capture.minX - actionWidth - gap,
        y: row.minY,
        width: actionWidth,
        height: 46
      )
      let single = CGRect(x: row.minX, y: row.minY, width: max(1, row.width - 54), height: 46)
      actions.capture.frame = capture
      actions.submit.frame = stacked && !state.showsPicker ? single : action
      picker.frame = CGRect(
        x: row.minX,
        y: row.midY - 16,
        width: max(1, action.minX - row.minX - 8),
        height: 32
      )
      actions.remove.frame = CGRect(x: row.minX, y: trackY, width: 44, height: 46)

      let start = actions.remove.isHidden ? row.minX : row.minX + 50
      let end = stacked ? row.maxX : capture.minX - gap
      let trackEnd = inline && state.showsPlayer ? action.minX - gap : end
      track.frame = CGRect(x: start, y: trackY, width: max(0, trackEnd - start), height: 46)
      actions.play.frame = track.playArea.offsetBy(dx: start, dy: trackY)
      actions.play.tintColor = .white

      owner?.resize(to: stacked ? 116 : 62)
      guard !bubble.isHidden else {
        return trackY
      }

      return layoutCard(in: row, above: trackY, inline: inline, single: single)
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
      let width = max(60, inline ? row.width : row.width - 54)
      setTextInset(inline ? action + 12 : 15)

      let height = textHeight(width: width)
      let bottom = track - 8 - (separate && state.showsPlayer ? 54 : 0)
      let rect = CGRect(x: row.minX, y: bottom - height, width: width, height: height)
      setBubble(rect)
      actions.submitText.frame =
        separate
        ? single.offsetBy(dx: 0, dy: -108)
        : CGRect(x: rect.maxX - action - 4, y: rect.maxY - 42, width: action, height: 38)
      return rect.minY
    }

    private func layoutEditor(in row: CGRect) -> CGFloat {
      let showAccessories = state.voice == nil && state.mode != .audioOnly
      let leading = accessory(owner?.leadingView, show: showAccessories)
      let trailing = accessory(owner?.trailingView, show: showAccessories)
      let start = row.minX + leading
      owner?.leadingView?.frame = CGRect(
        x: row.minX,
        y: row.minY,
        width: max(0, leading - 6),
        height: 46
      )
      owner?.trailingView?.frame = CGRect(
        x: row.maxX - 52 - trailing,
        y: row.minY,
        width: max(0, trailing - 6),
        height: 46
      )

      // The same words keep their line breaks until the first manual edit.
      let keepsColumn =
        state.voice != nil && state.usesDirectActions && !separatesActions(in: row)
      let width = max(60, row.width - leading - trailing - 54)
      setTextInset(keepsColumn ? directActionWidth - 42 : 15)
      let height = textHeight(width: width)
      let rect = CGRect(x: start, y: row.maxY - height, width: width, height: height)
      actions.submit.frame = CGRect(x: rect.maxX + 8 + trailing, y: row.minY, width: 46, height: 46)
      actions.capture.frame = state.mode == .audioOnly ? row : actions.submit.frame
      setBubble(rect)
      owner?.resize(to: height + 16)
      return rect.minY
    }

    private var directActionWidth: CGFloat {
      let font = UIFont.preferredFont(forTextStyle: .footnote)
      return max(86, min(120, ceil(font.pointSize * 4.4) + 34))
    }

    private func separatesActions(in row: CGRect) -> Bool {
      traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        || row.width - directActionWidth < 244
    }

    private func textHeight(width: CGFloat) -> CGFloat {
      let fit = field.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
      let height = min((field.font?.lineHeight ?? 21) * 4 + 24, bounds.height * 0.4)
      return max(46, min(max(revealHeight, ceil(fit.height)), ceil(height)))
    }

    private func setTextInset(_ trailing: CGFloat) {
      guard field.textContainerInset.right != trailing else {
        return
      }

      field.textContainerInset.right = trailing
    }

    private func setBubble(_ rect: CGRect) {
      bubble.bounds.size = rect.size
      bubble.center = CGPoint(x: rect.midX, y: rect.midY)
      glow.frame = bubble.bounds.insetBy(dx: -24, dy: -24)
      glow.radius = bubble.layer.cornerRadius
      viewport.frame = bubble.bounds
      UIView.performWithoutAnimation {
        field.frame = bubble.bounds
        placeholder.frame = bubble.bounds.insetBy(dx: 15, dy: 0)
      }

      if state.showsRecorder && !field.isDragging && !field.isDecelerating {
        let distance = field.followTailIfNeeded()
        if distance > 0 && field.animatesInk {
          viewport.slide(by: distance)
        }
      }
      viewport.updateFade(for: field)
    }

    private func accessory(_ view: UIView?, show: Bool) -> CGFloat {
      view?.isHidden = !show
      guard show, let view else {
        return 0
      }

      return min(70, max(44, view.intrinsicContentSize.width)) + 6
    }
  }

  // MARK: - Secondary actions

  extension ComposerSurface {
    private func layoutBackdrop(above top: CGFloat) {
      let views = [
        status, actions.enhance, actions.restore, actions.review, actions.undoEnhancement,
      ]
      let edge = views.filter { !$0.isHidden }.reduce(top) { min($0, $1.frame.minY) }
      let height = bounds.maxY - edge + 64
      let background = UIColor.systemBackground
      let opacity: CGFloat = UIAccessibility.isReduceTransparencyEnabled ? 1 : 0.96
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      backdrop.frame = CGRect(x: 0, y: bounds.maxY - height, width: bounds.width, height: height)
      backdrop.colors = [
        background.withAlphaComponent(0).cgColor,
        background.withAlphaComponent(opacity).cgColor,
        background.cgColor,
      ]
      CATransaction.commit()
    }

    private func layoutUtilities(above top: CGFloat, bounds: CGRect) {
      var cursor = top - 6
      let buttons = [actions.enhance, actions.restore, actions.undoEnhancement, actions.review]
        .filter { !$0.isHidden }
      if !buttons.isEmpty {
        var leading = bounds.minX
        cursor -= 44
        for button in buttons {
          let natural = max(44, button.intrinsicContentSize.width + 12)
          let width = min(natural, bounds.maxX - leading)
          button.frame = CGRect(x: leading, y: cursor, width: width, height: 44)
          leading += width + 6
        }

        cursor -= 6
      }

      guard let text = status.text, !text.isEmpty else {
        return
      }

      let size = status.sizeThatFits(
        CGSize(width: max(1, bounds.width - 20), height: .greatestFiniteMagnitude)
      )
      let height = max(26, ceil(size.height) + 8)
      status.frame = CGRect(
        x: bounds.minX,
        y: cursor - height,
        width: min(bounds.width, ceil(size.width) + 22),
        height: height
      )
    }
  }
#endif
