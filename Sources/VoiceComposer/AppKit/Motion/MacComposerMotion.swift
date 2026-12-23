#if os(macOS)
  import AppKit

  @MainActor
  final class ComposerMotion {
    let drop = ComposerDrop()
    let submission = SubmissionFeedback()
    let departures = Departures()
    private var nextDrop: DropFlight?
    private var duration: TimeInterval = 0
    private var arriving: [(NSView, TimeInterval)] = []

    func prepare(from previous: ComposerState, in view: ComposerSurface) {
      let state = view.state
      submission.update(in: view, from: previous)
      guard view.presented, view.bounds.width > 0 else {
        return
      }

      departures.prepare(in: view, from: previous)
      if previous.stage != state.stage {
        drop.stop()
        nextDrop = nil
      }

      if previous.showsPlayer && state.canReturn {
        view.track.disperse(in: view, returning: false)
      } else if previous.canReturn && state.showsPlayer {
        view.track.disperse(in: view, returning: true)
      }

      let heightChange =
        previous.voice?.fragment != state.voice?.fragment
        || previous.editor.reveal?.id != state.editor.reveal?.id

      let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      if previous.stage != state.stage || heightChange {
        duration = reduced ? 0 : 0.45
      }

      if previous.showsRecorder != state.showsRecorder {
        duration = reduced ? 0 : 0.55
      }

      if !reduced && previous.isOpening && state.stage == .recording {
        nextDrop = .card
      }
    }

    func controlsChanged(from previous: ComposerState, in view: ComposerSurface) {
      guard view.presented else {
        return
      }

      let buttons = view.buttons
      let state = view.state
      departures.leave(view, accepted: previous.submission != nil && state.notice == nil)

      if state.showsPlayer && !previous.showsPlayer {
        if previous.canReturn {
          arriving.append((buttons.capture, 0.18))
        }

        arriving.append((buttons.submit, 0.16))
        arriving.append((buttons.submitText, 0.18))
        arriving.append((view.picker, 0.15))
        if previous.showsRecorder {
          arriving.append((buttons.play, 0.07))
        }
      }

      let hidRemoval = !previous.showsTrack || previous.isDelayed
      if state.stage == .recording && previous.stage != .recording && hidRemoval {
        arriving.append((buttons.remove, 0.13))
      }

      if previous.showsPlayer && state.canReturn {
        arriving.append((buttons.restore, 0.17))
        arriving.append((view.status, 0.13))
        arriving.append((buttons.submit, 0.19))
      }

      if previous.submission == nil && state.submission != nil {
        // The tools above the text first have to leave the line the status takes.
        arriving.append((view.status, 0.13))
      }

      toolsChanged(from: previous, in: view)
    }

    func layout(_ view: ComposerSurface) {
      let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      var field: NSRect?
      if nextDrop == .card && !view.bubble.frame.isEmpty {
        // The idle field itself becomes the timeline. The card is a new object above it.
        field = view.bubble.frame
        view.bubble.frame = .zero
        view.scroll.frame = .zero
      }

      view.arrange(duration: reduced ? 0 : duration, timelineStart: field)
      duration = 0

      submission.align()
      view.track.reanchor(in: view)

      if reduced {
        drop.stop()
      } else if let nextDrop {
        switch nextDrop {
        case .card:
          drop.rise(.card, from: view.playback, into: view.bubble)
        case .enhancement:
          drop.rise(.enhancement, from: view.bubble, into: view.buttons.enhance)
        }
      }

      nextDrop = nil

      for (control, delay) in arriving where !control.isHidden {
        control.layer?.introduce(after: delay, scale: control === view.status ? 1 : 0.82)
      }

      arriving.removeAll(keepingCapacity: true)
    }

    func stop() {
      duration = 0
      nextDrop = nil
      arriving.removeAll()
      drop.stop()
      submission.cancel()
      departures.stop()
    }
  }

  // MARK: - Tools above the text

  extension ComposerMotion {
    private func toolsChanged(from previous: ComposerState, in view: ComposerSurface) {
      let buttons = view.buttons
      let state = view.state

      if !previous.canEdit && state.canEdit {
        arriving.append((buttons.edit, 0.08))
        if previous.showsRecorder && previous.submission == nil && !buttons.enhance.isHidden {
          nextDrop = .enhancement
        }
      }

      if previous.phase != .enhancing && state.phase == .enhancing {
        arriving.append((buttons.enhance, 0.04))
      }

      if !previous.canUndoEnhancement && state.canUndoEnhancement {
        arriving.append((buttons.undoEnhancement, 0.06))
      }
    }
  }

  // MARK: - Appearing controls

  extension CALayer {
    @MainActor
    func introduce(after delay: TimeInterval, scale: CGFloat) {
      let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = opacity
      fade.duration = reduced ? 0.12 : 0.2
      fade.fillMode = .backwards
      fade.beginTime = convertTime(CACurrentMediaTime(), from: nil) + (reduced ? 0 : delay)
      add(fade, forKey: "composerArrival")

      guard !reduced && scale != 1 else {
        return
      }

      let scaleIn = CAKeyframeAnimation(keyPath: "transform")
      scaleIn.values = [centeredScale(scale), centeredScale(1.03), transform]
      scaleIn.keyTimes = [0, 0.64, 1]
      scaleIn.duration = 0.36
      scaleIn.calculationMode = .cubic
      scaleIn.beginTime = fade.beginTime
      scaleIn.fillMode = .backwards
      add(scaleIn, forKey: "composerScale")
    }
  }

  extension CALayer {
    /// AppKit puts the anchor at a corner on many layers. Scale around the center
    /// without moving the layer or mutating AppKit's anchor point.
    func centeredScale(_ scale: CGFloat) -> CATransform3D {
      let horizontal = (0.5 - anchorPoint.x) * bounds.width
      let vertical = (0.5 - anchorPoint.y) * bounds.height
      let offset = CATransform3DMakeTranslation(horizontal * (1 - scale), vertical * (1 - scale), 0)
      return CATransform3DScale(offset, scale, scale, 1)
    }
  }
#endif
