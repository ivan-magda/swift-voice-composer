#if os(macOS)
  import AppKit

  /// A native control that remains reachable with Tab even when full keyboard access is off.
  final class ComposerButton: NSButton {
    var onPress: (() -> Void)?

    override var acceptsFirstResponder: Bool {
      isEnabled && !isHiddenOrHasHiddenAncestor
    }

    init(_ identifier: String) {
      super.init(frame: .zero)
      setAccessibilityIdentifier("voiceComposer." + identifier)
      imageScaling = .scaleProportionallyDown
      target = self
      action = #selector(pressed)
      controlSize = .large
      wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(_:)")
    }

    func configure(
      _ symbol: String,
      label: String,
      title: String = "",
      tint: NSColor? = nil
    ) {
      guard toolTip != label || self.title != title else {
        return
      }

      if #available(macOS 26, *), !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
        bezelStyle = .glass
        tintProminence = tint == nil ? .none : .primary
      } else {
        bezelStyle = .flexiblePush
      }

      bezelColor = tint
      self.title = title
      image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      imagePosition = title.isEmpty ? .imageOnly : .imageLeading
      toolTip = label
      setAccessibilityLabel(label)
    }

    override func keyDown(with event: NSEvent) {
      if event.keyCode == 49 {
        if !event.isARepeat {
          performClick(self)
        }
        return
      }

      super.keyDown(with: event)
    }

    @objc private func pressed() {
      guard isEnabled, !isHiddenOrHasHiddenAncestor else {
        return
      }

      onPress?()
    }
  }

  @MainActor
  final class ComposerButtons {
    let capture = ComposerButton("capture")
    let remove = ComposerButton("remove")
    let play = ComposerButton("play")
    let submit = ComposerButton("submit")
    let submitText = ComposerButton("submitText")
    let restore = ComposerButton("restore")
    let enhance = ComposerButton("enhance")
    let edit = ComposerButton("review")

    var all: [ComposerButton] {
      [capture, remove, play, submit, submitText, restore, enhance, edit]
    }

    func update(_ state: ComposerState, hasDelegate: Bool, offersEnhancement: Bool) {
      updateCapture(state)
      updateEditing(state, offersEnhancement: offersEnhancement)
      updateSubmission(state, hasDelegate: hasDelegate)

      remove.configure("trash", label: ComposerLabel.delete.title)
      remove.isHidden = !state.showsRecorder || state.stage == .preparing
      remove.isEnabled = state.submission == nil
      let playLabel: ComposerLabel = state.isPlaying ? .stop : .play
      play.configure(state.isPlaying ? "pause.fill" : "play.fill", label: playLabel.title)
      play.isEnabled = state.canPlay
      play.isHidden = !state.showsPlayer
    }
  }

  // MARK: - Available actions

  extension ComposerButtons {
    private func updateCapture(_ state: ComposerState) {
      capture.isHidden = state.stage == .editing
      let label: ComposerLabel
      let symbol: String
      switch state.stage {
      case .preparing:
        label = .cancel
        symbol = "xmark"
        capture.isEnabled = true
      case .recording:
        label = .pause
        symbol = "pause.fill"
        capture.isEnabled = true
      case .reviewing, .finishing:
        label = .resume
        symbol = "mic.badge.plus"
        capture.isEnabled = state.canResume
      default:
        label = .start
        symbol = "mic.fill"
        capture.isEnabled = state.canStart
      }

      capture.configure(
        symbol,
        label: label.title,
        title: state.mode == .audioOnly && state.stage == .idle ? label.title : "",
        tint: state.stage == .recording ? .systemRed : state.showsPlayer ? nil : .controlAccentColor
      )
    }

    private func updateEditing(_ state: ComposerState, offersEnhancement: Bool) {
      restore.isHidden = !state.canReturn
      restore.configure("arrow.uturn.backward", label: ComposerLabel.restore.title)
      let busy = state.phase == .enhancing
      enhance.isHidden = !busy && !offersEnhancement
      enhance.configure(
        busy ? "xmark" : "sparkles",
        label: busy ? ComposerLabel.cancelEnhancement.title : ComposerLabel.enhance.title,
        title: busy ? ComposerLabel.enhancing.title : ComposerLabel.enhance.title
      )

      let incomplete = state.voice?.recognition == .incomplete
      let label: ComposerLabel = incomplete ? .check : .edit
      edit.isHidden = !state.canEdit
      edit.configure("pencil", label: label.title, title: incomplete ? label.title : "")
    }

    private func updateSubmission(_ state: ComposerState, hasDelegate: Bool) {
      let direct = state.showsPlayer && state.usesDirectActions
      let symbol = state.configuration.submitAction == .send ? "arrow.up" : "checkmark"
      let title: String
      if direct {
        title = ComposerLabel.audio.title
      } else if state.stage == .editing && state.voice != nil && state.usesDirectActions {
        title = ComposerLabel.text.title
      } else {
        title = ""
      }

      submit.isHidden = !state.showsPlayer && state.stage != .editing
      submit.isEnabled = hasDelegate && state.canSubmit(state.primaryFormat)
      submit.configure(
        symbol,
        label: state.actionTitle(state.primaryFormat),
        title: title,
        tint: .controlAccentColor
      )

      submitText.isHidden = !direct
      submitText.isEnabled = hasDelegate && state.canSubmit(.text)
      submitText.configure(
        symbol,
        label: state.actionTitle(.text),
        title: ComposerLabel.text.title,
        tint: .controlAccentColor
      )
    }
  }
#endif
