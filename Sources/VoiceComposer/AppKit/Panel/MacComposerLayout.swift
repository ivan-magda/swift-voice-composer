#if os(macOS)
  import AppKit

  final class PanelCard: NSView {
    override var isFlipped: Bool { true }
    var playerColor = NSColor.controlAccentColor {
      didSet {
        if oldValue != playerColor {
          updateColors()
        }
      }
    }
    var isPlayer = false {
      didSet {
        guard oldValue != isPlayer else {
          return
        }

        let previous = layer?.presentation()?.backgroundColor ?? layer?.backgroundColor
        updateColors()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
          let fade = CABasicAnimation(keyPath: "backgroundColor")
          fade.fromValue = previous
          fade.toValue = layer?.backgroundColor
          fade.duration = 0.27
          layer?.add(fade, forKey: "playerTint")
        }
      }
    }

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      layer?.cornerCurve = .continuous
      layer?.cornerRadius = 16
      layer?.shadowOpacity = 0.075
      layer?.shadowOffset = CGSize(width: 0, height: -1)
      layer?.shadowRadius = 5
      updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      updateColors()
    }

    private func updateColors() {
      effectiveAppearance.performAsCurrentDrawingAppearance {
        let background: NSColor = isPlayer ? playerColor : .textBackgroundColor
        layer?.backgroundColor = background.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth =
          NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 1.5 : 0.75
      }
    }
  }

  extension ComposerSurface {
    func arrange(duration: TimeInterval, timelineStart: NSRect? = nil) {
      let width = max(1, min(680, bounds.width - 24))
      let row = NSRect(
        x: floor((bounds.width - width) / 2),
        y: bounds.maxY - 45,
        width: width,
        height: 36
      )

      let lastTop = bubble.layer?.presentation()?.frame.minY ?? bubble.frame.minY
      let top: CGFloat
      if state.showsRecorder {
        top = layoutVoice(row, duration: duration, start: timelineStart)
      } else {
        top = layoutEditor(row, duration: duration)
      }

      layoutUtilities(above: top, in: row)

      if !bubble.isHidden && duration > 0 && lastTop > 0 && lastTop != top {
        followCard(by: lastTop - top, duration: duration)
      }
    }
  }

  // MARK: - Main controls

  extension ComposerSurface {
    private func layoutVoice(
      _ row: NSRect,
      duration: TimeInterval,
      start timelineStart: NSRect?
    ) -> CGFloat {
      owner?.leadingView?.isHidden = true
      owner?.trailingView?.isHidden = true

      // The rightmost control stays at the same point through pause and resume.
      // A second click there cannot hit a newly available submission button.
      let actionWidth: CGFloat = state.usesDirectActions ? 86 : 38
      let capture = NSRect(x: row.maxX - 38, y: row.minY, width: 38, height: 36)
      let send = NSRect(
        x: capture.minX - 6 - actionWidth,
        y: row.minY,
        width: actionWidth,
        height: 36
      )
      buttons.capture.frame = capture
      buttons.layoutGlyph()
      buttons.submit.frame = send
      picker.frame = NSRect(
        x: row.minX,
        y: row.midY - 15,
        width: max(1, send.minX - row.minX - 6),
        height: 30
      )

      let trackRow = row.offsetBy(dx: 0, dy: state.showsPicker ? -42 : 0)
      let audioOnly = state.mode == .audioOnly
      let start = audioOnly ? row.minX + 42 : row.minX
      let end = state.showsPlayer ? send.minX - 6 : capture.minX - 6
      let width = state.showsPicker ? row.width : max(1, end - start)
      let playerFrame = NSRect(x: start, y: trackRow.minY, width: width, height: 36)
      layoutPlayer(playerFrame, duration: duration, start: timelineStart)
      owner?.resize(to: state.showsPicker ? 96 : 54)

      let trash = NSRect(x: row.minX, y: trackRow.minY, width: 36, height: 36)
      buttons.remove.frame =
        audioOnly ? trash : capture.offsetBy(dx: 0, dy: trackRow.minY - row.minY - 42)
      guard !bubble.isHidden else {
        return trackRow.minY
      }

      let column = state.usesDirectActions ? send.minX : capture.minX
      let textWidth = max(1, column - row.minX - 6)
      let line = NSRect(x: row.minX, y: trackRow.minY - 42, width: textWidth, height: 36)
      buttons.submitText.frame = send.offsetBy(dx: 0, dy: line.minY - row.minY)

      return placeBubble(in: line, duration: duration)
    }

    private func layoutPlayer(_ frame: NSRect, duration: TimeInterval, start: NSRect?) {
      playback.place(frame, duration: duration, from: start)
      let playing = state.showsPlayer
      let width = min(78, frame.width)
      let button = NSRect(x: (frame.width - width) / 2, y: 4, width: width, height: 28)
      buttons.play.frame = button
      time.frame = NSRect(x: 6, y: 9, width: 79, height: 18)
      let start: CGFloat = playing ? 2 : 90
      let slider = NSRect(x: start, y: 6, width: max(1, frame.width - start - 2), height: 24)
      track.frame = slider
    }

    private func layoutEditor(_ row: NSRect, duration: TimeInterval) -> CGFloat {
      let hidden = state.mode == .audioOnly || state.voice != nil
      let leading = placeAccessory(owner?.leadingView, in: row, hidden: hidden, leading: true)
      let trailing = placeAccessory(owner?.trailingView, in: row, hidden: hidden, leading: false)
      let action = NSRect(x: row.maxX - 38, y: row.minY, width: 38, height: 36)
      buttons.capture.frame = state.mode == .audioOnly ? row : action

      // Preserve the column width while the same words move into or out of the player.
      let column: CGFloat = state.voice != nil && state.usesDirectActions ? 130 : 38
      buttons.submit.frame = NSRect(x: row.maxX - column, y: row.minY, width: column, height: 36)
      let width = max(1, row.width - column - 6 - leading - trailing)
      let line = NSRect(x: row.minX + leading, y: row.minY, width: width, height: 36)
      let top = placeBubble(in: line, duration: duration)
      owner?.resize(to: row.maxY - top + 18)
      return top
    }

    private func placeAccessory(
      _ view: NSView?,
      in row: NSRect,
      hidden: Bool,
      leading: Bool
    ) -> CGFloat {
      view?.isHidden = hidden
      guard !hidden, let view else {
        return 0
      }

      let width = max(36, min(76, view.intrinsicContentSize.width))
      let origin = leading ? row.minX : row.maxX - 44 - width
      view.frame = NSRect(x: origin, y: row.minY, width: width, height: row.height)
      return width + 6
    }
  }

  // MARK: - Transcript and accessories

  extension ComposerSurface {
    private func placeBubble(in line: NSRect, duration: TimeInterval) -> CGFloat {
      let measure = field.measure(width: line.width)
      let previous = state.editor.reveal == nil ? 0 : bubble.bounds.height
      let height = max(36, min(max(previous, measure), 120, floor(bounds.height * 0.4)))
      let rect = NSRect(x: line.minX, y: line.maxY - height, width: line.width, height: height)
      bubble.place(rect, duration: duration)
      glow.frame = bubble.bounds.insetBy(dx: -24, dy: -24)
      glow.radius = bubble.layer?.cornerRadius ?? 16
      scroll.place(NSRect(origin: .zero, size: rect.size), duration: duration)
      field.minSize = NSSize(width: 0, height: rect.height)
      field.setFrameSize(NSSize(width: rect.width, height: max(height, measure)))
      return rect.minY
    }

    private func followCard(by distance: CGFloat, duration: TimeInterval) {
      let views: [NSView] = [
        buttons.edit, buttons.restore, buttons.enhance, buttons.undoEnhancement,
        buttons.submitText, status,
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

    private func layoutUtilities(above top: CGFloat, in row: NSRect) {
      var cursor = top - 6
      let tools = [buttons.enhance, buttons.restore, buttons.undoEnhancement, buttons.edit]
        .filter { !$0.isHidden }
      if !tools.isEmpty {
        var leading = row.minX
        cursor -= 34
        for tool in tools {
          let width = min(max(1, row.maxX - leading), max(36, tool.intrinsicContentSize.width + 4))
          tool.frame = NSRect(x: leading, y: cursor, width: width, height: 34)
          leading += width + 4
        }
        cursor -= 4
      }

      if !status.isHidden {
        status.preferredMaxLayoutWidth = max(1, row.width - 8)
        let height = ceil(status.intrinsicContentSize.height) + 2
        let width = min(row.width, ceil(status.intrinsicContentSize.width) + 8)
        status.frame = NSRect(x: row.minX, y: cursor - height, width: width, height: height)
      }
    }
  }

  // MARK: - Interrupted transitions

  extension NSView {
    fileprivate func place(_ target: NSRect, duration: TimeInterval, from start: NSRect? = nil) {
      if let start {
        frame = start
      }
      guard frame != target else {
        return
      }

      let positioned = !frame.isEmpty
      // The presentation still holds the last committed frame, not an explicit start.
      let current = start == nil ? layer?.presentation() ?? layer : layer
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
      group.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.2, 0.15, 1)
      layer.add(group, forKey: movement)
    }
  }
#endif
