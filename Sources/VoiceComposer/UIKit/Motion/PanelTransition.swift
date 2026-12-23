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
    private let departures: [Departure]
    private let height: CGFloat

    init(in surface: ComposerSurface, from previous: ComposerState) {
      visible = Set(Self.controls(of: surface).filter { !$0.isHidden })
      height = surface.standingHeight
      departures = Self.departures(from: surface, previous: previous)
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
      let persistent = Self.controls(of: surface).filter(visible.contains)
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
        surface.drop.rise(.enhancement, from: surface.bubble, into: surface.actions.enhance)
      }

      UIView.performWithoutAnimation {
        if opens {
          // The idle field itself becomes the timeline. The card is a new object above it.
          surface.track.frame = field.offsetBy(dx: 0, dy: shift)
        } else {
          restore(origins, on: surface, shift: shift)
        }
      }

      arrive(on: surface, from: previous)
      depart(from: surface, previous: previous)
    }
  }

  // MARK: - Before the change

  extension PanelTransition {
    private static func departures(
      from surface: ComposerSurface,
      previous: ComposerState
    ) -> [Departure] {
      let next = surface.state
      guard next.canRemoveControls(shownIn: previous), surface.presented,
        !UIAccessibility.isReduceMotionEnabled
      else {
        return []
      }

      var views = controls(of: surface)

      // After typing, the field is already empty and has nothing to say goodbye to.
      let clears = next.stage == .idle && previous.stage != .idle
      if clears && !surface.bubble.isHidden && !surface.field.text.isEmpty {
        views.append(surface.viewport)
      }

      return views.compactMap { departure(of: $0, from: surface) }
    }

    private static func departure(of view: UIView, from surface: ComposerSurface) -> Departure? {
      guard !view.isHidden, let copy = copy(of: view) else {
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

    /// Puts what stays on screen back where it was, ready to travel to its new place.
    private func restore(
      _ origins: [(UIView, CGRect)],
      on surface: ComposerSurface,
      shift: CGFloat
    ) {
      for (view, frame) in origins where !view.isHidden {
        // Resizing would drag a button's titles apart and clip a longer status.
        let titled = view is PanelButton || view === surface.status
        let size = titled ? view.frame.size : frame.size
        view.frame = CGRect(origin: frame.origin, size: size).offsetBy(dx: 0, dy: shift)

        if view === surface.actions.submitText {
          // It is smaller inside the card than beside the editor.
          view.center = CGPoint(x: frame.midX, y: frame.midY + shift)
        }

        if view is PanelButton {
          view.layoutIfNeeded()
        }
      }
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
        surface.track, surface.status, actions.capture, actions.remove,
        actions.play, actions.submitText, actions.submitAudio, actions.enhance, actions.restore,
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
      for control in Self.controls(of: surface) where !control.isHidden {
        guard !visible.contains(control),
          let delay = arrivalDelay(of: control, on: surface, from: previous)
        else {
          continue
        }

        let wide = control === surface.status
        control.layer.add(.appearance(after: delay), forKey: "composerEntrance")
        control.layer.add(
          .arrival(of: "transform.scale", from: wide ? 0.94 : 0.6, after: delay),
          forKey: "composerGrowth"
        )
      }
    }

    /// `nil` for a control that something else already brings on screen.
    private func arrivalDelay(
      of control: UIView,
      on surface: ComposerSurface,
      from previous: ComposerState
    ) -> TimeInterval? {
      let actions = surface.actions
      let returns = previous.canReturn && surface.state.showsPlayer

      switch control {
      case surface.track:
        return nil
      case actions.play where returns:
        // Particles assemble the whole capsule, including this glyph.
        return nil
      case actions.enhance where surface.drop.isRising:
        return nil
      case actions.play:
        return 0.06
      case surface.status, actions.restore:
        // The card first has to sink from under the place where these two appear.
        return entersEditor(surface, from: previous) ? 0.24 : 0.12
      case actions.submitText, actions.submitAudio:
        return returns ? 0.24 : 0.14
      default:
        return returns ? 0.20 : 0.08
      }
    }

    private func depart(from surface: ComposerSurface, previous: ComposerState) {
      let crumbles = entersEditor(surface, from: previous)
      let accepted = previous.submission != nil && surface.state.notice == nil
      let shift = surface.standingHeight - height

      for departure in departures {
        let view = departure.view
        let clears = view === surface.viewport
        guard view.isHidden || clears else {
          continue
        }

        // The pale player only uncovers its burning picture, which the particles carry away.
        let isPlayer = view === surface.track || view === surface.actions.play
        if clears || (view === surface.track && surface.state.stage == .idle) {
          // The placeholder waits until the sent words or the player have left its line.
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

        let keepsSize = clears || view === surface.track || (crumbles && isPlayer)
        // The field lands where the timeline was.
        let duration = clears ? 0.24 : 0.16
        Self.fadeOut(copy, duration: duration, rises: accepted, shrinks: !keepsSize)
      }
    }

    private static func fadeOut(
      _ copy: UIView,
      duration: TimeInterval,
      rises: Bool,
      shrinks: Bool
    ) {
      UIView.animate(
        withDuration: duration,
        delay: 0,
        options: [.curveEaseOut, .allowUserInteraction]
      ) {
        copy.alpha = 0

        if rises {
          // What was sent leaves toward the document.
          copy.transform = CGAffineTransform(translationX: 0, y: -22)
        } else if shrinks {
          copy.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        }
      } completion: { _ in
        copy.removeFromSuperview()
      }
    }
  }
#endif
