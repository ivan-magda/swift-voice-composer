#if os(macOS)
  import AppKit

  /// A control that is no longer needed leaves a short-lived copy behind.
  /// The copies live in one layer that never takes a click.
  final class Departures: NSView {
    private struct Departure {
      let view: NSView
      let copy: NSView
      /// Less than one when the control leaves before it has fully appeared.
      let opacity: Float
    }

    private var waiting: [Departure] = []

    override var isFlipped: Bool { true }

    init() {
      super.init(frame: .zero)
      wantsLayer = true
      setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init()")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      nil
    }

    override func accessibilityChildren() -> [Any]? {
      []
    }

    /// Call while the previous state is still on screen.
    func prepare(in surface: ComposerSurface, from previous: ComposerState, unseen: Set<NSView>) {
      waiting.removeAll()
      let mayLeave = surface.state.canRemoveControls(shownIn: previous)
      guard mayLeave, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
        return
      }

      for button in buttons(of: surface) where button.isOnScreen && !unseen.contains(button) {
        let copy = button.departingCopy(withSymbol: button !== surface.launchedButton)
        waiting.append(Departure(view: button, copy: copy, opacity: button.shownOpacity))
      }

      let pictured = picturedViews(of: surface, from: previous)
      for view in pictured where view.isOnScreen && !unseen.contains(view) {
        if let copy = PictureView(of: view, in: surface) {
          waiting.append(Departure(view: view, copy: copy, opacity: view.shownOpacity))
        }
      }
    }

    /// Call after the new state has decided which controls remain.
    func leave(_ surface: ComposerSurface, accepted: Bool) {
      frame = surface.bounds
      for departure in waiting {
        let clears = departure.view === surface.scroll
        // One status replaces another, and the new one fades in below the copy.
        let isReplaced = departure.view === surface.status && !surface.status.isHidden
        guard clears || isReplaced || departure.view.isHidden else {
          continue
        }

        let isPlayer = departure.view === surface.playback
        if clears || (isPlayer && surface.state.stage == .idle) {
          // The placeholder waits until the sent words or the player have left its line.
          surface.field.layer?.introduce(after: 0.16, scale: 1)
        }

        addSubview(departure.copy)
        let whole = clears || isPlayer || isReplaced
        fade(departure.copy, from: departure.opacity, rises: accepted, shrinks: !whole)
      }

      waiting.removeAll()
    }

    func stop() {
      waiting.removeAll()
      for copy in subviews {
        copy.removeFromSuperview()
      }
    }
  }

  // MARK: - Members

  extension Departures {
    private func buttons(of surface: ComposerSurface) -> [ComposerButton] {
      let buttons = surface.buttons
      return [
        buttons.capture, buttons.remove, buttons.submitText, buttons.submitAudio, buttons.enhance,
        buttons.restore, buttons.undoEnhancement, buttons.edit,
      ]
    }

    private func picturedViews(
      of surface: ComposerSurface,
      from previous: ComposerState
    ) -> [NSView] {
      let next = surface.state
      var views: [NSView] = previous.status == next.status ? [] : [surface.status]

      // The pale player only uncovers its burning picture, which the particles carry away.
      views.append(surface.playback)

      let clears = next.stage == .idle && previous.stage != .idle && !surface.field.string.isEmpty
      if clears {
        views.append(surface.scroll)
      }

      // A leaving timeline already carries its digits.
      if next.showsTrack {
        views.append(surface.time)
      }

      return views
    }
  }

  // MARK: - Fade

  extension Departures {
    private func fade(_ copy: NSView, from opacity: Float, rises: Bool, shrinks: Bool) {
      guard let layer = copy.layer else {
        copy.removeFromSuperview()
        return
      }

      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = opacity
      fade.toValue = 0

      let travel = CABasicAnimation(keyPath: "transform")
      travel.fromValue = CATransform3DIdentity

      if rises {
        // What was sent leaves toward the document.
        travel.toValue = CATransform3DMakeTranslation(0, -PanelMetrics.control / 2, 0)
      } else {
        travel.toValue = shrinks ? layer.centeredScale(0.7) : CATransform3DIdentity
      }

      let group = CAAnimationGroup()
      group.animations = [fade, travel]
      group.duration = shrinks ? 0.17 : 0.24
      group.timingFunction = CAMediaTimingFunction(name: .easeOut)
      group.fillMode = .forwards
      group.isRemovedOnCompletion = false

      CATransaction.begin()
      CATransaction.setCompletionBlock { [weak copy] in
        copy?.removeFromSuperview()
      }

      layer.add(group, forKey: "composerDeparture")
      CATransaction.commit()
    }
  }

  // MARK: - Copies

  extension NSView {
    fileprivate var isOnScreen: Bool {
      !isHidden && !bounds.isEmpty && shownOpacity > 0.05
    }

    fileprivate var shownOpacity: Float {
      (layer?.presentation() ?? layer)?.opacity ?? 1
    }
  }

  /// A still picture of a view that has no glass of its own.
  private final class PictureView: NSView {
    override var isFlipped: Bool { true }

    init?(of view: NSView, in surface: NSView) {
      // Caching a label draws its translucent words twice, and they would darken as they leave.
      let label = view as? NSTextField
      guard let picture = label?.textBitmap()?.image ?? Self.picture(of: view) else {
        return nil
      }

      super.init(frame: view.convert(view.bounds, to: surface))
      wantsLayer = true
      layer?.contents = picture
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(of:in:)")
    }

    private static func picture(of view: NSView) -> CGImage? {
      guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        return nil
      }

      view.cacheDisplay(in: view.bounds, to: picture)
      return picture.cgImage
    }
  }
#endif
