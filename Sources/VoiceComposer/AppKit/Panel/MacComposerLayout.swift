#if os(macOS)
  import AppKit

  private typealias Metrics = PanelMetrics

  extension ComposerSurface {
    /// The row of buttons takes this much of the card below the words.
    private static let actionRow = Metrics.innerControl + Metrics.actionInset

    func arrange(duration: TimeInterval) {
      let width = max(1, min(Metrics.maximumWidth, bounds.width - 2 * Metrics.sideInset))
      let row = NSRect(
        x: floor((bounds.width - width) / 2),
        y: bounds.maxY - Metrics.bottomInset - Metrics.control,
        width: width,
        height: Metrics.control
      )

      let lastTop = bubble.layer?.presentation()?.frame.minY ?? bubble.frame.minY
      let top: CGFloat
      if state.showsRecorder {
        top = layoutVoice(in: row, duration: duration)
      } else {
        top = layoutEditor(in: row, duration: duration)
      }

      layoutUtilities(above: top, in: row)

      if duration > 0 && lastTop > 0 && lastTop != top {
        followCard(by: lastTop - top, duration: duration)
      }
    }
  }

  // MARK: - States

  extension ComposerSurface {
    private func layoutVoice(in row: NSRect, duration: TimeInterval) -> CGFloat {
      owner?.leadingView?.isHidden = true
      owner?.trailingView?.isHidden = true
      layoutActions(in: row, duration: duration)

      // The card floats above the document, so only its lowest row is reserved.
      owner?.resize(to: Metrics.bar)
      guard state.mode != .audioOnly else {
        bubble.place(row, duration: duration)
        alignGlow()
        return row.minY
      }

      return placeCard(in: row, actionRow: Self.actionRow, duration: duration)
    }

    private func layoutEditor(in row: NSRect, duration: TimeInterval) -> CGFloat {
      let top: CGFloat
      // A spoken draft keeps the row below its words, even after the first edit retires
      // the recording. Otherwise the card would jump under the first key.
      if state.isSpoken {
        owner?.leadingView?.isHidden = true
        owner?.trailingView?.isHidden = true
        layoutActions(in: row, duration: duration)
        top = placeCard(in: row, actionRow: Self.actionRow, duration: duration)
      } else {
        let action = trailingAction(in: row, width: Metrics.innerControl)
        buttons.capture.place(action, duration: duration)
        buttons.layoutGlyph()

        let width = submitWidth(of: buttons.submitText)
        buttons.submitText.frame = trailingAction(in: row, width: width)

        let hidden = state.mode == .audioOnly
        let taken = buttons.submitText.isHidden ? action.width : width
        let margins = layoutAccessories(in: row, beside: taken, hidden: hidden)
        top = placeCard(in: row, margins: margins, duration: duration)
      }

      owner?.resize(to: row.maxY - top + 2 * Metrics.bottomInset)
      return top
    }
  }

  // MARK: - Buttons inside the card

  extension ComposerSurface {
    /// The button of the main format stands at the edge from the first take to the editor.
    /// The one beside it stays at the same point through pause and resume, so a second click
    /// there cannot hit a submission button that has just become available.
    private func layoutActions(in row: NSRect, duration: TimeInterval) {
      let main = state.primaryFormat == .text ? buttons.submitText : buttons.submitAudio
      let other = main === buttons.submitText ? buttons.submitAudio : buttons.submitText

      main.frame = trailingAction(in: row, width: submitWidth(of: main))

      let height = Metrics.innerControl
      let capture = NSRect(
        x: main.frame.minX - Metrics.separation - height,
        y: main.frame.minY,
        width: height,
        height: height
      )
      buttons.capture.place(capture, duration: duration)
      buttons.layoutGlyph()

      let otherWidth = submitWidth(of: other)
      other.frame = NSRect(
        x: capture.minX - Metrics.gap - otherWidth,
        y: capture.minY,
        width: otherWidth,
        height: height
      )

      buttons.remove.frame = NSRect(
        x: row.minX + Metrics.actionInset,
        y: capture.minY,
        width: height,
        height: height
      )

      let start = row.minX + Metrics.actionInset + (buttons.remove.isHidden ? 0 : height + 2)
      let end = (other.isHidden ? capture : other.frame).minX - Metrics.separation
      layoutPlayer(
        in: NSRect(x: start, y: capture.minY, width: max(1, end - start), height: height)
      )
    }

    private func trailingAction(in row: NSRect, width: CGFloat) -> NSRect {
      NSRect(
        x: row.maxX - Metrics.actionInset - width,
        y: row.maxY - Metrics.actionInset - Metrics.innerControl,
        width: width,
        height: Metrics.innerControl
      )
    }

    private func submitWidth(of button: ComposerButton) -> CGFloat {
      guard !button.title.isEmpty else {
        return Metrics.innerControl
      }

      return max(Metrics.innerControl, ceil(button.intrinsicContentSize.width))
    }

    private func layoutPlayer(in frame: NSRect) {
      playback.frame = frame
      waves.frame = bounds

      let digits = max(79, ceil(time.intrinsicContentSize.width))
      time.frame = NSRect(x: 4, y: (frame.height - 18) / 2, width: digits, height: 18)

      let badge = buttons.playWidth(for: state.voice?.duration ?? 0)
      buttons.play.frame = NSRect(x: 0, y: 0, width: badge, height: frame.height)

      let start = (state.showsPlayer ? badge : digits) + 8
      let width = frame.width - start
      track.frame = NSRect(x: start, y: 2, width: max(1, width), height: frame.height - 4)
      // A few bars say nothing. The time and the button still do.
      track.alphaValue = width < Metrics.minimumTrackWidth ? 0 : 1
    }

    /// The host's own controls stand inside the card too. Returns the margins of the words.
    private func layoutAccessories(
      in row: NSRect,
      beside action: CGFloat,
      hidden: Bool
    ) -> (leading: CGFloat, trailing: CGFloat) {
      let leading = accessoryWidth(of: owner?.leadingView, in: row, hidden: hidden)
      let trailing = accessoryWidth(of: owner?.trailingView, in: row, hidden: hidden)
      let inset = Metrics.actionInset

      var place = NSRect(
        x: row.minX + inset,
        y: row.maxY - inset - Metrics.innerControl,
        width: leading,
        height: Metrics.innerControl
      )
      owner?.leadingView?.frame = place

      let edge = row.maxX - inset - action
      place.origin.x = edge - inset - trailing
      place.size.width = trailing
      owner?.trailingView?.frame = place

      let taken = row.maxX - edge
      return (leading, trailing > 0 ? taken + trailing + inset : taken)
    }

    private func accessoryWidth(of view: NSView?, in row: NSRect, hidden: Bool) -> CGFloat {
      view?.isHidden = hidden
      guard !hidden, let view else {
        return 0
      }

      let count = [owner?.leadingView, owner?.trailingView].compactMap { $0 }.count
      return Metrics.accessoryWidth(for: view.fittingSize.width, in: row.width, count: count)
    }
  }

  // MARK: - Card

  extension ComposerSurface {
    /// The card is the surface under the words and the buttons. Its lower edge stays in place.
    private func placeCard(
      in row: NSRect,
      margins: (leading: CGFloat, trailing: CGFloat) = (0, 0),
      actionRow: CGFloat = 0,
      duration: TimeInterval
    ) -> CGFloat {
      let width = max(1, row.width - margins.leading - margins.trailing)
      let measure = field.measure(width: width)
      let previous = state.editor.reveal == nil ? 0 : scroll.bounds.height
      let height = max(
        Metrics.control,
        min(max(previous, measure), 120, floor(bounds.height * 0.4))
      )

      let total = height + actionRow
      let rect = NSRect(x: row.minX, y: row.maxY - total, width: row.width, height: total)
      bubble.place(rect, duration: duration)
      alignGlow()

      scroll.place(
        NSRect(x: margins.leading, y: 0, width: width, height: height),
        duration: duration
      )
      field.minSize = NSSize(width: 0, height: height)
      field.setFrameSize(NSSize(width: width, height: max(height, measure)))
      return rect.minY
    }

    private func alignGlow() {
      glow.frame = bubble.bounds.insetBy(dx: -VoiceGlowView.margin, dy: -VoiceGlowView.margin)
      glow.radius = bubble.layer?.cornerRadius ?? Metrics.cornerRadius
    }

    private func followCard(by distance: CGFloat, duration: TimeInterval) {
      let views: [NSView] = [
        buttons.edit, buttons.restore, buttons.enhance, buttons.undoEnhancement, status,
      ]
      for view in views where !view.isHidden {
        let travel = CABasicAnimation(keyPath: "position.y")
        travel.fromValue = distance
        travel.toValue = 0
        travel.isAdditive = true
        travel.duration = duration
        travel.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.2, 0.15, 1)
        view.layer?.add(travel, forKey: "followCard")
      }
    }
  }

  // MARK: - Interrupted transitions

  extension NSView {
    fileprivate func place(_ target: NSRect, duration: TimeInterval) {
      guard frame != target else {
        return
      }

      let positioned = !frame.isEmpty
      let current = layer?.presentation() ?? layer
      let origin = current?.position
      let extent = current?.bounds.size

      frame = target
      guard positioned, let layer, let origin, let extent else {
        return
      }

      let movement = "composerMove"
      let interrupted = layer.animation(forKey: movement) != nil
      guard duration > 0 || interrupted else {
        return
      }

      // The two animations share a curve. A wrapping line grows upward while
      // the bottom edge stays fixed at the same distance from the player.
      let move = CABasicAnimation(keyPath: "position")
      move.fromValue = origin
      move.toValue = layer.position

      let resize = CABasicAnimation(keyPath: "bounds.size")
      resize.fromValue = extent
      resize.toValue = layer.bounds.size

      let group = CAAnimationGroup()
      group.animations = [move, resize]
      group.duration = duration > 0 ? duration : 0.15
      group.fillMode = .backwards
      group.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.2, 0.15, 1)
      layer.add(group, forKey: movement)
    }
  }
#endif
