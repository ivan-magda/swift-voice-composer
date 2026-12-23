#if canImport(UIKit)
  import UIKit

  // MARK: - Hardware keyboard

  extension ComposerSurface {
    /// While a take is recorded or reviewed, no field has the focus. UIKit looks for commands
    /// along the responder chain, so the panel itself has to be its first link.
    override var canBecomeFirstResponder: Bool {
      state.hasDraft
    }

    override var keyCommands: [UIKeyCommand]? {
      guard state.hasDraft else {
        return nil
      }

      let primary = state.primaryFormat
      var commands = [
        submission(of: primary, modifiers: .command),
        submission(of: primary == .text ? .audio : .text, modifiers: [.command, .alternate]),
      ]
      .compactMap { $0 }

      if state.stage == .preparing || state.stage == .recording {
        commands.append(
          command(
            UIKeyCommand.inputEscape,
            title: state.captureOffer.title,
            action: #selector(stopListening)
          )
        )
      }

      if state.offersPlayback {
        commands.append(
          command(
            " ",
            title: (state.isPlaying ? ComposerLabel.stop : .play).title,
            action: #selector(togglePlayback)
          )
        )
      }

      return commands
    }

    /// Call when the person turns to the panel. The keyboard of a host's field leaves with it.
    func takeFocus() {
      if !field.isFirstResponder {
        becomeFirstResponder()
      }
    }

    func releaseFocusIfIdle() {
      if isFirstResponder && !state.hasDraft {
        resignFirstResponder()
      }
    }
  }

  // MARK: - Commands

  extension ComposerSurface {
    private func submission(
      of format: MessageFormat,
      modifiers: UIKeyModifierFlags
    ) -> UIKeyCommand? {
      guard let control = state.submitControl(for: format) else {
        return nil
      }

      return command(
        "\r",
        modifiers: modifiers,
        title: control.label,
        action: format == .text ? #selector(submitText) : #selector(submitAudio)
      )
    }

    private func command(
      _ input: String,
      modifiers: UIKeyModifierFlags = [],
      title: String,
      action: Selector
    ) -> UIKeyCommand {
      let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
      command.discoverabilityTitle = title
      command.wantsPriorityOverSystemBehavior = true
      return command
    }

    @objc private func submitText() {
      press(actions.submitText)
    }

    @objc private func submitAudio() {
      press(actions.submitAudio)
    }

    /// The same path as a tap, so the light circles the button and its symbol takes off.
    private func press(_ button: PanelButton) {
      guard !button.isHidden, button.isEnabled, !button.isPending else {
        return
      }

      button.sendActions(for: .primaryActionTriggered)
    }

    /// Escape stops listening and never discards what was said.
    @objc private func stopListening() {
      perform(.capture)
    }

    @objc private func togglePlayback() {
      perform(.play)
    }
  }
#endif
