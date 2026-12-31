#if os(macOS)
  import AppKit

  extension ComposerSurface {
    var containsFocus: Bool {
      (window?.firstResponder as? NSView)?.isDescendant(of: self) == true
    }

    func updateFocus(from previous: ComposerState) {
      guard let window else {
        return
      }

      if previous.showsRecorder && state.phase == .editing {
        focus(field)
        field.scrollRangeToVisible(state.editor.selection)
        return
      }

      if let responder = window.firstResponder, responder !== window {
        // A deliberate focus change still wins.
        deferredFocus = nil
        guard containsFocus else {
          return
        }
      }

      // Proofreading temporarily disables the player and submit buttons.
      guard state.phase != .enhancing else {
        return
      }

      if previous.phase == .enhancing, let control = deferredFocus as? NSControl,
        control.isEnabled, !control.isHiddenOrHasHiddenAncestor
      {
        focus(control)
        return
      }

      let enteringReview = previous.stage != .reviewing || previous.voice?.isReadable != true
      if state.offersPlayback && (enteringReview || deferredFocus != nil) {
        focus(buttons.play)
      } else if state.stage == .recording && previous.stage != .recording {
        focus(buttons.capture)
      } else if state.stage == .idle && (previous.showsRecorder || previous.isOpening) {
        focus(buttons.capture)
      } else if deferredFocus != nil && field.isEditable {
        focus(field)
      }
    }

    private func focus(_ view: NSView) {
      deferredFocus = nil
      window?.makeFirstResponder(view)
    }

    func announceStatus(from previous: ComposerState) {
      guard let window, NSWorkspace.shared.isVoiceOverEnabled else {
        return
      }

      let label: ComposerLabel?
      if state.isOpening && !previous.isOpening {
        label = .preparing
      } else if let status = state.status, status != previous.status {
        label = status
      } else if state.canEdit && !previous.canEdit {
        label = .edit
      } else {
        label = nil
      }

      if let label {
        NSAccessibility.post(
          element: window,
          notification: .announcementRequested,
          userInfo: [
            .announcement: label.title,
            .priority: NSAccessibilityPriorityLevel.medium.rawValue,
          ]
        )
      }
    }
  }

  extension NSView {
    /// Call before disabling or hiding a control. AppKit would move its focus to the next
    /// key view, which can be the host's document.
    func yieldFocus() {
      guard let focused = window?.firstResponder as? NSView, focused.isDescendant(of: self) else {
        return
      }

      window?.makeFirstResponder(nil)
    }
  }
#endif
