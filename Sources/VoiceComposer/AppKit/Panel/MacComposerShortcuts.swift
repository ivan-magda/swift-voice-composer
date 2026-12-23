#if os(macOS)
  import AppKit

  // MARK: - Keyboard shortcuts

  /// Shortcuts belong to the panel only while it has the focus. The host keeps its own meaning
  /// of the same keys everywhere else in the window.
  extension ComposerSurface {
    /// A control that was disabled under the focus has not given it away.
    private var ownsFocus: Bool {
      containsFocus || (returnsFocus && window?.firstResponder === window)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
      guard ownsFocus, state.hasDraft, let format = submittedFormat(for: event) else {
        return super.performKeyEquivalent(with: event)
      }

      // A press that comes too early must not reach a command of the host.
      let button = format == .text ? buttons.submitText : buttons.submitAudio
      if !event.isARepeat && !button.isHidden && button.isEnabled {
        button.performClick(nil)
      }

      return true
    }

    /// Escape stops listening and never discards what was said.
    override func cancelOperation(_ sender: Any?) {
      switch state.stage {
      case .preparing, .recording:
        capture()
      default:
        nextResponder?.tryToPerform(#selector(cancelOperation(_:)), with: sender)
      }
    }

    /// Clicking a button does not focus it on the Mac, so a take started with the pointer
    /// would leave the shortcuts to the host.
    func takeFocus() {
      if !containsFocus {
        window?.makeFirstResponder(buttons.capture)
      }
    }

    private func submittedFormat(for event: NSEvent) -> MessageFormat? {
      guard event.type == .keyDown, ["\r", "\u{3}"].contains(event.charactersIgnoringModifiers)
      else {
        return nil
      }

      let primary = state.primaryFormat
      switch event.modifierFlags.intersection([.command, .option, .shift, .control]) {
      case .command:
        return primary
      case [.command, .option]:
        return primary == .text ? .audio : .text
      default:
        return nil
      }
    }
  }
#endif
