#if canImport(UIKit)
  import UIKit

  /// Remembers what was on screen before a change. Controls that stay travel from there,
  /// new ones grow in place, and removed ones leave a short-lived copy behind.
  @MainActor
  struct PanelTransition {
    private struct Departure {
      let view: UIView
      let copy: UIView
      let frame: CGRect
    }

    private let visible: Set<UIView>
    /// Buttons that stay on screen but turn into another control.
    private let replaced: Set<UIView>
    private let departures: [Departure]
    private let height: CGFloat

    init(in surface: ComposerSurface, from previous: ComposerState) {
      let controls = Self.controls(of: surface)
      visible = Set(controls.filter { !$0.isHidden })
      height = surface.standingHeight

      // With direct actions the same button sends audio, then the edited text.
      let next = surface.state
      var replaced: Set<UIView> = []
      if previous.usesDirectActions && previous.showsPlayer != next.showsPlayer {
        replaced.insert(surface.actions.submit)
      }

      // Without text the same button is a whole row at rest and a circle while recording.
      let startsOrEnds = (previous.stage == .idle) != (next.stage == .idle)
      if next.mode == .audioOnly && startsOrEnds {
        replaced.insert(surface.actions.capture)
      }
      self.replaced = replaced

      // Neither a spoken word nor a keystroke removes a control.
      let leaves =
        previous.phase != next.phase || previous.status != next.status
        || previous.canEdit != next.canEdit || previous.canReturn != next.canReturn
        || previous.canUndoEnhancement != next.canUndoEnhancement
      guard leaves, surface.presented, !UIAccessibility.isReduceMotionEnabled else {
        departures = []
        return
      }

      // After typing, the field is already empty and has nothing to say goodbye to.
      let clears =
        next.stage == .idle && previous.stage != .idle && !surface.bubble.isHidden
        && !surface.field.text.isEmpty
      departures = (controls + (clears ? [surface.viewport] : [])).compactMap { view in
        guard !view.isHidden, let copy = Self.copy(of: view) else {
          return nil
        }

        if view === surface.submission.launched, let button = copy as? UIButton {
          button.configuration?.imageColorTransformer = UIConfigurationColorTransformer { _ in
            .clear
          }
        }

        let layer = view.layer.presentation() ?? view.layer
        guard layer.opacity > 0.05 else {
          return nil
        }

        let parent = view.superview ?? surface
        copy.alpha = CGFloat(layer.opacity)
        return Departure(view: view, copy: copy, frame: parent.convert(layer.frame, to: surface))
      }
    }

    func changesControls(in surface: ComposerSurface) -> Bool {
      Set(Self.controls(of: surface).filter { !$0.isHidden }) != visible
    }

    /// Reduced motion: nothing travels, and only new controls fade in at their places.
    func settle(_ surface: ComposerSurface) {
      UIView.performWithoutAnimation {
        surface.settle()
      }

      for control in Self.controls(of: surface) where !control.isHidden {
        if !visible.contains(control) {
          control.layer.add(.appearance(duration: 0.12), forKey: "composerEntrance")
        }
      }
    }

    func prepare(_ surface: ComposerSurface, from previous: ComposerState) {
      let actions = surface.actions
      let controls = Self.controls(of: surface)
      let persistent = controls.filter { visible.contains($0) && !replaced.contains($0) }
      let origins = (Self.anchors(of: surface) + persistent).map { ($0, $0.frame) }
      let field = surface.bubble.frame
      let standing = surface.standingHeight
      surface.measure()
      // Places are counted from the top, and the panel may have been given another bottom edge.
      let shift = surface.standingHeight - standing

      let opens = previous.isOpening && surface.state.stage == .recording
      if opens {
        surface.drop.rise(.card, from: surface.track, into: surface.bubble)
      } else if offersEnhancement(on: surface, after: previous) {
        surface.drop.rise(.enhancement, from: surface.bubble, into: actions.enhance)
      }

      UIView.performWithoutAnimation {
        if opens {
          // The idle field itself becomes the timeline. The card is a new object above it.
          surface.track.frame = field.offsetBy(dx: 0, dy: shift)
          return
        }

        for (view, frame) in origins where !view.isHidden {
          // Resizing would drag a button's titles apart and clip a longer status.
          let titled = view is PanelButton || view === surface.status
          let size = titled ? view.frame.size : frame.size
          view.frame = CGRect(origin: frame.origin, size: size).offsetBy(dx: 0, dy: shift)
          if view is PanelButton {
            view.layoutIfNeeded()
          }
        }
      }

      // The departing copies already show what these buttons were.
      for case let button as PanelButton in replaced {
        button.finishExchange()
      }

      arrive(on: surface, from: previous)
      depart(from: surface, previous: previous)
    }
  }

  // MARK: - Members

  extension PanelTransition {
    private static func anchors(of surface: ComposerSurface) -> [UIView] {
      [surface.bubble, surface.viewport, surface.glow]
    }

    private static func controls(of surface: ComposerSurface) -> [UIView] {
      let actions = surface.actions
      return [
        surface.track, surface.picker, surface.status, actions.capture, actions.remove,
        actions.play, actions.submit, actions.submitText, actions.enhance, actions.restore,
        actions.undoEnhancement, actions.review,
      ]
    }

    /// A snapshot of glass is an opaque square. A second button keeps the material.
    private static func copy(of view: UIView) -> UIView? {
      guard let button = view as? PanelButton else {
        return view.snapshotView(afterScreenUpdates: false)
      }

      return button.departingCopy()
    }

    private func entersEditor(_ surface: ComposerSurface, from previous: ComposerState) -> Bool {
      previous.showsPlayer && surface.state.canReturn
    }

    private func offersEnhancement(
      on surface: ComposerSurface,
      after previous: ComposerState
    ) -> Bool {
      let button = surface.actions.enhance
      return !button.isHidden && !visible.contains(button) && surface.state.phase == .reviewing
        && previous.showsRecorder && previous.submission == nil
    }
  }

  // MARK: - Arrivals and departures

  extension PanelTransition {
    private func arrive(on surface: ComposerSurface, from previous: ComposerState) {
      let actions = surface.actions
      let returns = previous.canReturn && surface.state.showsPlayer
      let opensEditor = entersEditor(surface, from: previous)

      for control in Self.controls(of: surface) where !control.isHidden {
        guard !visible.contains(control) || replaced.contains(control) else {
          continue
        }

        let delay: TimeInterval
        switch control {
        case surface.track:
          continue
        case actions.play where returns:
          // Particles assemble the whole capsule, including this glyph.
          continue
        case actions.enhance where surface.drop.isRising:
          continue
        case actions.capture where surface.state.stage == .idle && replaced.contains(control):
          // The row of buttons fades straight into the one that takes its place.
          delay = 0
        case actions.play:
          delay = 0.06
        case surface.status, actions.restore:
          // The card first has to sink from under the place where these two appear.
          delay = opensEditor ? 0.24 : 0.12
        case actions.submit, actions.submitText, surface.picker:
          delay = returns ? 0.24 : 0.14
        default:
          delay = returns ? 0.20 : 0.08
        }

        let isRow = control === actions.capture && surface.state.stage == .idle
        let wide = isRow || control === surface.status || control === surface.picker
        control.layer.add(.appearance(after: delay), forKey: "composerEntrance")
        control.layer.add(
          .arrival(of: "transform.scale", from: wide ? 0.94 : 0.6, after: delay),
          forKey: "composerGrowth"
        )
      }
    }

    private func depart(from surface: ComposerSurface, previous: ComposerState) {
      let crumbles = entersEditor(surface, from: previous)
      let accepted = previous.submission != nil && surface.state.notice == nil
      let shift = surface.standingHeight - height

      for departure in departures {
        let view = departure.view
        let clears = view === surface.viewport
        guard view.isHidden || replaced.contains(view) || clears else {
          continue
        }

        // Particles already carry the player away.
        guard !(crumbles && (view === surface.track || view === surface.actions.play)) else {
          continue
        }

        if clears {
          // The placeholder waits until the sent words have left its line.
          surface.placeholder.layer.add(.appearance(after: 0.16), forKey: "composerEntrance")
        }

        let copy = departure.copy
        copy.isUserInteractionEnabled = false
        copy.accessibilityElementsHidden = true
        UIView.performWithoutAnimation {
          // A button that lays out inside the fade would grow its material from a dot.
          copy.frame = departure.frame.offsetBy(dx: 0, dy: shift)
          surface.insertSubview(copy, aboveSubview: surface.bubble)
          copy.layoutIfNeeded()
        }

        let isRow = view === surface.actions.capture && previous.stage == .idle
        let whole = isRow || clears || view === surface.track
        UIView.animate(
          // The field lands where the timeline was.
          withDuration: clears ? 0.24 : 0.16,
          delay: 0,
          options: [.curveEaseOut, .allowUserInteraction]
        ) {
          copy.alpha = 0
          if accepted {
            // What was sent leaves toward the document.
            copy.transform = CGAffineTransform(translationX: 0, y: -22)
          } else if !whole {
            copy.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
          }
        } completion: { _ in
          copy.removeFromSuperview()
        }
      }
    }
  }
#endif
