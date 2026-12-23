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
        fadeColor(from: previous)
      }
    }

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      layer?.cornerCurve = .continuous
      layer?.cornerRadius = PanelMetrics.cornerRadius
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
  }

  // MARK: - Colors

  extension PanelCard {
    private func updateColors() {
      effectiveAppearance.performAsCurrentDrawingAppearance {
        let background: NSColor = isPlayer ? playerColor : .textBackgroundColor
        layer?.backgroundColor = background.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth =
          NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 1.5 : 0.75
      }
    }

    private func fadeColor(from previous: CGColor?) {
      guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
        return
      }

      let fade = CABasicAnimation(keyPath: "backgroundColor")
      fade.fromValue = previous
      fade.toValue = layer?.backgroundColor
      fade.duration = 0.27
      layer?.add(fade, forKey: "playerTint")
    }
  }

  private typealias Metrics = PanelMetrics

  extension ComposerSurface {
    private static let directActionWidth: CGFloat = 86

    func arrange(duration: TimeInterval, timelineStart: NSRect? = nil) {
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
        top = layoutVoice(in: row, duration: duration, start: timelineStart)
      } else {
        top = layoutEditor(in: row, duration: duration)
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
      in row: NSRect,
      duration: TimeInterval,
      start timelineStart: NSRect?
    ) -> CGFloat {
      owner?.leadingView?.isHidden = true
      owner?.trailingView?.isHidden = true

      // The rightmost control stays at the same point through pause and resume.
      // A second click there cannot hit a newly available submission button.
      let gap = Metrics.gap
      let actionWidth = state.usesDirectActions ? Self.directActionWidth : Metrics.action
      let capture = NSRect(
        x: row.maxX - Metrics.action,
        y: row.minY,
        width: Metrics.action,
        height: row.height
      )
      let send = NSRect(
        x: capture.minX - gap - actionWidth,
        y: row.minY,
        width: actionWidth,
        height: row.height
      )

      buttons.capture.frame = capture
      buttons.layoutGlyph()
      buttons.submit.frame = send

      picker.frame = NSRect(
        x: row.minX,
        y: row.midY - 15,
        width: max(1, send.minX - row.minX - gap),
        height: 30
      )

      let trackRow = row.offsetBy(dx: 0, dy: state.showsPicker ? -Metrics.row : 0)
      let start = state.mode == .audioOnly ? row.minX + Metrics.row : row.minX
      let end = (state.showsPlayer ? send : capture).minX - gap
      let width = state.showsPicker ? row.width : max(1, end - start)
      let playerFrame = NSRect(x: start, y: trackRow.minY, width: width, height: row.height)
      layoutPlayer(in: playerFrame, duration: duration, start: timelineStart)
      placeTrash(in: trackRow, beside: capture)

      owner?.resize(to: state.showsPicker ? Metrics.bar + Metrics.row : Metrics.bar)

      guard !bubble.isHidden else {
        return trackRow.minY
      }

      let column = state.usesDirectActions ? send.minX : capture.minX
      let line = NSRect(
        x: row.minX,
        y: trackRow.minY - Metrics.row,
        width: max(1, column - row.minX - gap),
        height: row.height
      )
      buttons.submitText.frame = send.offsetBy(dx: 0, dy: line.minY - row.minY)

      return placeBubble(in: line, duration: duration)
    }

    private func placeTrash(in row: NSRect, beside capture: NSRect) {
      let button = NSRect(x: row.minX, y: row.minY, width: row.height, height: row.height)
      let above = NSRect(
        origin: NSPoint(x: capture.minX, y: row.minY - Metrics.row),
        size: capture.size
      )
      buttons.remove.frame = state.mode == .audioOnly ? button : above
    }

    private func layoutPlayer(in frame: NSRect, duration: TimeInterval, start: NSRect?) {
      playback.place(frame, duration: duration, from: start)

      let playing = state.showsPlayer
      let digitsWidth = buttons.playWidth(for: state.voice?.duration ?? 0)
      let badge = min(frame.width, max(78, digitsWidth))
      let button = NSRect(x: (frame.width - badge) / 2, y: 4, width: badge, height: 28)
      buttons.play.frame = button
      track.badgeWidth = badge

      let digits = max(79, ceil(time.intrinsicContentSize.width))
      time.frame = NSRect(x: 6, y: 9, width: digits, height: 18)

      let start = playing ? 2 : time.frame.maxX + 5
      let slider = NSRect(x: start, y: 6, width: max(1, frame.width - start - 2), height: 24)
      track.frame = slider
    }

    private func layoutEditor(in row: NSRect, duration: TimeInterval) -> CGFloat {
      let hidden = state.mode == .audioOnly || state.voice != nil
      let leading = placeAccessory(owner?.leadingView, in: row, hidden: hidden, leading: true)
      let trailing = placeAccessory(owner?.trailingView, in: row, hidden: hidden, leading: false)

      let action = NSRect(
        x: row.maxX - Metrics.action,
        y: row.minY,
        width: Metrics.action,
        height: row.height
      )
      buttons.capture.frame = state.mode == .audioOnly ? row : action

      // Preserve the column width while the same words move into or out of the player.
      let keepsColumn = state.voice != nil && state.usesDirectActions
      let column =
        Metrics.action + (keepsColumn ? Self.directActionWidth + Metrics.gap : 0)
      buttons.submit.frame = NSRect(
        x: row.maxX - column,
        y: row.minY,
        width: column,
        height: row.height
      )

      let width = max(1, row.width - column - Metrics.gap - leading - trailing)
      let line = NSRect(
        x: row.minX + leading,
        y: row.minY,
        width: width,
        height: row.height
      )

      let top = placeBubble(in: line, duration: duration)
      owner?.resize(to: row.maxY - top + 2 * Metrics.bottomInset)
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

      let count = [owner?.leadingView, owner?.trailingView].compactMap { $0 }.count
      let width = Metrics.accessoryWidth(for: view.fittingSize.width, in: row.width, count: count)
      let origin = leading ? row.minX : row.maxX - Metrics.action - Metrics.gap - width
      view.frame = NSRect(x: origin, y: row.minY, width: width, height: row.height)
      return width + Metrics.accessoryGap
    }
  }

  // MARK: - Transcript and accessories

  extension ComposerSurface {
    private func placeBubble(in line: NSRect, duration: TimeInterval) -> CGFloat {
      let measure = field.measure(width: line.width)
      let previous = state.editor.reveal == nil ? 0 : bubble.bounds.height
      let height = max(
        Metrics.control,
        min(max(previous, measure), 120, floor(bounds.height * 0.4))
      )

      let rect = NSRect(x: line.minX, y: line.maxY - height, width: line.width, height: height)
      bubble.place(rect, duration: duration)

      glow.frame = bubble.bounds.insetBy(dx: -VoiceGlowView.margin, dy: -VoiceGlowView.margin)
      glow.radius = bubble.layer?.cornerRadius ?? Metrics.cornerRadius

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
      let edge = layoutTools(above: top - 6, in: row)
      layoutStatus(above: edge, in: row)
    }

    /// Returns the edge where the status may start.
    private func layoutTools(above bottom: CGFloat, in row: NSRect) -> CGFloat {
      let tools = [buttons.enhance, buttons.restore, buttons.undoEnhancement, buttons.edit]
        .filter { !$0.isHidden }
      let widths = tools.map { tool in
        min(row.width, max(36, tool.intrinsicContentSize.width + 4))
      }

      var cursor = bottom
      for line in Metrics.rows(of: widths, in: row.width, gap: 4).reversed() {
        var leading = row.minX
        cursor -= 34

        for index in line {
          tools[index].frame = NSRect(x: leading, y: cursor, width: widths[index], height: 34)
          leading += widths[index] + 4
        }

        cursor -= 4
      }

      return cursor
    }

    private func layoutStatus(above bottom: CGFloat, in row: NSRect) {
      guard !status.isHidden else {
        return
      }

      status.preferredMaxLayoutWidth = max(1, row.width - 8)
      let height = ceil(status.intrinsicContentSize.height) + 2
      let width = min(row.width, ceil(status.intrinsicContentSize.width) + 8)
      status.frame = NSRect(x: row.minX, y: bottom - height, width: width, height: height)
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
