#if canImport(UIKit)
  import UIKit

  private typealias Metrics = PanelMetrics

  extension ComposerSurface {
    func arrange() {
      let area = CGRect(
        x: max(Metrics.sideInset, (bounds.width - rowWidth) / 2),
        y: 0,
        width: rowWidth,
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

      // Keep the pause location free of confirmation actions, even on an immediate stop.
      let capture = CGRect(
        x: row.maxX - Metrics.action,
        y: row.minY,
        width: Metrics.action,
        height: row.height
      )
      actions.capture.frame = capture

      let remove = CGRect(x: row.minX, y: row.minY, width: 44, height: row.height)
      actions.remove.frame = remove

      let start = actions.remove.isHidden ? row.minX : remove.maxX + Metrics.toolGap
      let end = capture.minX - Metrics.gap
      let timeline = CGRect(x: start, y: row.minY, width: max(0, end - start), height: row.height)

      let button = submitSize
      let hasAction = !actions.submitAudio.isHidden
      track.reservedWidth = hasAction ? button.width + 2 * Metrics.actionInset : 0
      place(
        actions.submitAudio,
        in: CGRect(
          x: timeline.maxX - Metrics.actionInset - button.width,
          y: timeline.midY - button.height / 2,
          width: button.width,
          height: button.height
        )
      )
      placeTrack(timeline)

      owner?.resize(to: Metrics.bar)
      return bubble.isHidden ? row.minY : layoutCard(in: row)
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

    /// The finished card reaches the edge of the row to hold its action.
    /// The words keep their column, so no line breaks anew.
    private func layoutCard(in row: CGRect) -> CGFloat {
      let width = row.width - (state.showsPlayer ? 0 : Metrics.action + Metrics.gap)
      setTextInset(width - field.textContainerInset.left - spokenColumn(in: row))

      let height = textHeight(width: width)
      let rect = CGRect(
        x: row.minX,
        y: row.minY - Metrics.gap - height,
        width: width,
        height: height
      )
      setBubble(rect)

      let button = submitSize
      place(
        actions.submitText,
        in: CGRect(
          x: row.maxX - Metrics.actionInset - button.width,
          y: rect.maxY - Metrics.actionInset - button.height,
          width: button.width,
          height: button.height
        )
      )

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

      let action = CGRect(
        x: row.maxX - editorActionWidth,
        y: row.minY,
        width: editorActionWidth,
        height: row.height
      )
      owner?.trailingView?.frame = CGRect(
        x: action.minX - trailing,
        y: row.minY,
        width: max(0, trailing - Metrics.accessoryGap),
        height: row.height
      )

      // The same words keep their line breaks. Improved ones get the whole field.
      let improved = state.editor.reveal != nil || state.editor.beforeEnhancement != nil
      let width = max(60, action.minX - Metrics.gap - trailing - start)
      let spoken = width - field.textContainerInset.left - spokenColumn(in: row)
      setTextInset(state.voice != nil && !improved ? spoken : nil)

      let height = textHeight(width: width)
      let rect = CGRect(x: start, y: row.maxY - height, width: width, height: height)

      place(actions.submitText, in: action)
      actions.capture.frame = action

      setBubble(rect)
      owner?.resize(to: height + 2 * Metrics.bottomInset)
      return rect.minY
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
        // Right-to-left prompts start at the edge where the button stands.
        let inset = field.textContainerInset
        placeholder.frame = bubble.bounds.inset(
          by: UIEdgeInsets(top: 0, left: inset.left, bottom: 0, right: inset.right)
        )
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

  // MARK: - Submission buttons

  extension ComposerSurface {
    /// Short titles need room for the words beside them. Otherwise only the symbols stay.
    var showsSubmitTitles: Bool {
      state.configuration.submitButtonStyle == .titleAndIcon
        && !traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        && rowWidth - titledColumnMargin >= Metrics.minimumSpokenColumn
        && titledTimelineWidth >= Metrics.minimumTrackWidth
    }

    private var rowWidth: CGFloat {
      min(Metrics.maximumWidth, max(0, bounds.width - 2 * Metrics.sideInset))
    }

    private var titledWidth: CGFloat {
      max(72, PanelButtons.width(of: [ComposerLabel.text.title, ComposerLabel.audio.title]))
    }

    private var titledColumnMargin: CGFloat {
      2 * field.textContainerInset.left + titledWidth + Metrics.gap
    }

    /// What a titled button would leave for the waveform beside it.
    private var titledTimelineWidth: CGFloat {
      let ends = Metrics.control + Metrics.toolGap + Metrics.gap + Metrics.action
      return track.timelineWidth(
        in: rowWidth - ends,
        beside: titledWidth,
        limit: state.configuration.maximumRecordingDuration
      )
    }

    /// The buttons inside the card and the player.
    private var submitSize: CGSize {
      let height = Metrics.innerControl
      return CGSize(width: showsSubmitTitles ? titledWidth : height, height: height)
    }

    private var editorActionWidth: CGFloat {
      showsSubmitTitles && state.stage == .editing ? titledWidth : Metrics.action
    }

    /// Only the place animates. A button that is resized inside an animation, such as the
    /// keyboard's, keeps its symbol where the previous size had it.
    private func place(_ button: PanelButton, in frame: CGRect) {
      if button.bounds.size != frame.size {
        UIView.performWithoutAnimation {
          button.bounds.size = frame.size
          button.setNeedsLayout()
          button.layoutIfNeeded()
        }
      }

      button.center = CGPoint(x: frame.midX, y: frame.midY)
    }

    /// The width of the words from the first take to the editor.
    private func spokenColumn(in row: CGRect) -> CGFloat {
      guard showsSubmitTitles else {
        return max(60, row.width - Metrics.action - Metrics.gap - 2 * field.textContainerInset.left)
      }

      return row.width - titledColumnMargin
    }
  }
#endif
