#if os(macOS)
  import AppKit

  extension ComposerSurface {
    func yieldCaptureFocus(_ previous: ComposerState) {
      guard previous.stage == .recording, state.showsPlayer,
        window?.firstResponder === buttons.capture
      else {
        return
      }

      // Before the pause button is disabled, keep AppKit from advancing to an
      // unrelated document control. A deliberate focus change still wins.
      window?.makeFirstResponder(nil)
    }

    func updateFocus(_ previous: ComposerState) {
      guard let window else {
        return
      }

      if previous.showsRecorder && state.stage == .editing {
        window.makeFirstResponder(field)
        field.scrollRangeToVisible(state.editor.selection)
        return
      }

      if let focus = window.firstResponder, focus !== window {
        guard let control = focus as? NSView, control.isDescendant(of: self) else {
          return
        }
      }

      let enteringReview = previous.stage != .reviewing || previous.voice?.isReadable != true
      if state.canPlay && enteringReview {
        window.makeFirstResponder(buttons.play)
      } else if state.stage == .recording && previous.stage != .recording {
        window.makeFirstResponder(buttons.capture)
      } else if state.stage == .idle && (previous.showsRecorder || previous.isOpening) {
        window.makeFirstResponder(buttons.capture)
      }
    }

    func announceStatus(_ previous: ComposerState) {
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
            .announcement: label.title, .priority: NSAccessibilityPriorityLevel.medium.rawValue,
          ]
        )
      }
    }
  }

#endif
