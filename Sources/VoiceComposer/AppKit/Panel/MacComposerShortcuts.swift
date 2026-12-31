#if os(macOS)
  import AppKit

  // MARK: - Keyboard shortcuts

  /// Shortcuts belong to the panel only while it has the focus. The host keeps its own meaning
  /// of the same keys everywhere else in the window.
  extension ComposerSurface {
    /// A control that was disabled under the focus has not given it away.
    private var ownsFocus: Bool {
      containsFocus || (deferredFocus != nil && window?.firstResponder === window)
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

    /// Escape stops listening and never discards what was said. At any other time the key goes
    /// on to the window, where it can press the Cancel button of the host.
    override func keyDown(with event: NSEvent) {
      guard event.keyCode == 53, [.preparing, .recording].contains(state.stage) else {
        super.keyDown(with: event)
        return
      }

      capture()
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
