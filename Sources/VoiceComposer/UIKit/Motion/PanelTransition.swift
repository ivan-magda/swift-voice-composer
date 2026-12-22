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
    private let replaced: Set<UIView>
    private let departures: [Departure]

    init(in surface: ComposerSurface, from previous: ComposerState) {
      let controls = Self.controls(of: surface)
      visible = Set(controls.filter { !$0.isHidden })

      // With direct actions the same button sends audio, then the edited text.
      let next = surface.state
      let changesMeaning = previous.usesDirectActions && previous.showsPlayer != next.showsPlayer
      replaced = changesMeaning ? [surface.actions.submit] : []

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

    func prepare(_ surface: ComposerSurface, from previous: ComposerState) {
      let actions = surface.actions
      let controls = Self.controls(of: surface)
      let persistent = controls.filter { visible.contains($0) && !replaced.contains($0) }
      let origins = (Self.anchors(of: surface) + persistent).map { ($0, $0.frame) }
      let field = surface.bubble.frame
      let track = surface.track.frame
      let confirmation = actions.submitText.frame

      // The keyboard should slide in with the animated pass that follows this measurement.
      let focuses = surface.focusAfterLayout
      surface.focusAfterLayout = false
      UIView.performWithoutAnimation {
        surface.setNeedsLayout()
        surface.layoutIfNeeded()
      }
      surface.focusAfterLayout = focuses

      let opens = previous.isOpening && surface.state.stage == .recording
      if opens {
        surface.drop.rise(.card, from: surface.track, into: surface.bubble)
      } else if offersEnhancement(on: surface, after: previous) {
        surface.drop.rise(.enhancement, from: surface.bubble, into: actions.enhance)
      }

      UIView.performWithoutAnimation {
        if opens {
          // The idle field itself becomes the timeline. The card is a new object above it.
          surface.track.frame = field
          return
        }

        if !visible.contains(actions.play) && visible.contains(surface.track) {
          // The glyph sits beside the capsule's digits, which are already in place.
          actions.play.frame = actions.play.frame.offsetBy(
            dx: track.minX - surface.track.frame.minX,
            dy: track.minY - surface.track.frame.minY
          )
        }

        for (view, frame) in origins where !view.isHidden {
          // Resizing would drag a button's titles apart and clip a longer status.
          let titled = view is PanelButton || view === surface.status
          let size = titled ? view.frame.size : frame.size
          view.frame = CGRect(origin: frame.origin, size: size)
          if view is PanelButton {
            view.layoutIfNeeded()
          }
        }

        if entersEditor(surface, from: previous) && visible.contains(actions.submitText) {
          // The confirmation of the words leaves the card together with the words.
          actions.submit.frame = confirmation
        }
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
      let enters = entersEditor(surface, from: previous)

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
        case actions.submit where enters:
          continue
        case actions.play:
          delay = 0.06
        case surface.status:
          delay = 0.12
        case actions.submit, actions.submitText, surface.picker:
          delay = returns ? 0.24 : 0.14
        default:
          delay = returns ? 0.20 : 0.08
        }

        let wide = control === surface.status || control === surface.picker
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
          copy.frame = departure.frame
          surface.insertSubview(copy, aboveSubview: surface.bubble)
          copy.layoutIfNeeded()
        }

        let whole = clears || view === surface.track
        UIView.animate(
          withDuration: whole ? 0.24 : 0.17,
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
