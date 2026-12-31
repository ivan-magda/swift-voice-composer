#if os(macOS)
  import AppKit

  @MainActor
  final class ComposerButtons {
    private let glyph = CaptureGlyph()
    let capture = ComposerButton(identifier: "capture")
    let remove = ComposerButton(identifier: "remove")
    let play = ComposerButton(identifier: "play")
    let submitText = ComposerButton(identifier: "submitText")
    let submitAudio = ComposerButton(identifier: "submitAudio")
    let restore = ComposerButton(identifier: "restore")
    let undoEnhancement = ComposerButton(identifier: "undoEnhancement")
    let enhance = ComposerButton(identifier: "enhance")
    let edit = ComposerButton(identifier: "review")

    init() {
      enhance.isHidden = true
      glyph.frame = capture.bounds
      capture.addSubview(glyph)
    }

    /// Room for the whole duration, so the digits can change during playback.
    func playWidth(for duration: TimeInterval) -> CGFloat {
      let digits = Waveform.time(duration) as NSString
      return ceil(digits.size(withAttributes: [.font: ComposerButton.playbackFont]).width) + 34
    }

    func layoutGlyph() {
      glyph.frame = capture.bounds
    }

    var all: [ComposerButton] {
      [capture, remove, play, submitText, submitAudio, restore, undoEnhancement, enhance, edit]
    }

    func update(_ state: ComposerState, hasDelegate: Bool, enhancement: EnhancementOffer) {
      updateCapture(state)
      updateEditing(state, enhancement: enhancement)
      updateSubmission(state, hasDelegate: hasDelegate)

      remove.configure("trash", label: ComposerLabel.delete.title, style: .quiet)
      remove.isHidden = !state.showsTrack || (state.stage == .preparing && state.isDelayed)
      remove.isEnabled = state.submission == nil

      play.isEnabled = state.offersPlayback
      play.isHidden = !state.showsPlayer
    }
  }

  // MARK: - Available actions

  extension ComposerButtons {
    private func updateCapture(_ state: ComposerState) {
      capture.isHidden = state.stage == .editing

      let offer = state.captureOffer
      let symbol: String?
      let style: ComposerButton.Style

      switch offer {
      case .cancel:
        symbol = "xmark"
        style = .quiet
      case .pause:
        symbol = nil
        style = .recording
      case .resume:
        symbol = nil
        style = .quiet
      default:
        symbol = "mic.fill"
        // Beside a text field the microphone is one of two ways in. Alone it is the only one.
        style = state.mode == .audioOnly ? .prominent(state.configuration.theme.mainColor) : .quiet
      }

      capture.isEnabled = state.canCapture
      glyph.update(state)
      capture.configure(symbol, label: offer.title, style: style)
    }

    private func updateEditing(_ state: ComposerState, enhancement: EnhancementOffer) {
      restore.isHidden = !state.canReturn
      restore.configure("waveform", label: ComposerLabel.restore.title)

      undoEnhancement.isHidden = !state.canUndoEnhancement
      undoEnhancement.configure(
        "arrow.uturn.backward",
        label: ComposerLabel.undoEnhancement.title
      )

      let busy = state.phase == .enhancing
      // Keep the button in place between keystrokes without accepting a stale request.
      if enhancement != .checking {
        enhance.isHidden = !busy && enhancement != .available
      }

      enhance.isEnabled = enhancement != .checking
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
      let style = state.configuration.submitButtonStyle

      for (button, format) in [(submitText, MessageFormat.text), (submitAudio, .audio)] {
        guard let control = state.submitControl(for: format) else {
          button.isHidden = true
          continue
        }

        // The main button waits in its place while a take is recorded, so the row never shifts.
        let ready = state.showsPlayer || state.stage == .editing
        button.isHidden = !(ready || (control.isPrimary && state.showsRecorder))
        button.isEnabled = hasDelegate && control.isEnabled

        // In one row the place no longer tells what the second button sends.
        let titled = !control.isPrimary || style == .titleAndIcon
        button.configure(
          control.symbol,
          label: control.label,
          title: titled ? "\u{2009}" + control.title : "",
          style: control.isPrimary
            ? .prominent(state.configuration.theme.mainColor)
            : .outlined,
          shortcut: control.isPrimary ? "⌘↩" : "⌥⌘↩"
        )
      }
    }
  }
#endif
