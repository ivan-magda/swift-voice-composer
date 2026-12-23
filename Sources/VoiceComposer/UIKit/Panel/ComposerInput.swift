#if canImport(UIKit)
  import UIKit

  // MARK: - User input

  extension ComposerSurface: UITextViewDelegate {
    func textView(
      _ textView: UITextView,
      shouldChangeTextIn range: NSRange,
      replacementText text: String
    ) -> Bool {
      // The field keeps the keyboard for the next message while this one is accepted.
      state.submission == nil
    }

    func textViewDidChange(_ textView: UITextView) {
      acceptInput()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
      guard textView.text == state.editor.text else {
        return
      }

      acceptInput()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
      viewport.updateFade(for: field)
    }

    private func acceptInput() {
      guard !applying, field.isEditable, state.submission == nil else {
        return
      }

      let edit = EditorEvent.edit(
        field.text,
        selection: field.selectedRange,
        composing: field.markedTextRange != nil
      )
      owner?.act(.editor(edit))
    }

    @objc func pickedFormat() {
      UISelectionFeedbackGenerator().selectionChanged()
      owner?.act(.select(picker.selectedSegmentIndex == 1 ? .audio : .text))
    }

    func openEditor(at offset: Int) {
      owner?.act(.editor(.openEditor(offset: offset)))
    }

    func perform(_ role: PanelRole) {
      guard let owner else {
        return
      }

      switch role {
      case .capture:
        handleCapture(owner)
      case .remove:
        owner.act(.discard)
      case .play:
        owner.act(.player(.togglePlayback))
      case .submit:
        submission.source = actions.submit
        owner.confirm(state.primaryFormat)
      case .submitText:
        submission.source = actions.submitText
        owner.confirm(.text)
      case .restore:
        owner.act(.editor(.returnToRecording))
      case .undoEnhancement:
        owner.act(.editor(.undoEnhancement))
      case .enhance:
        owner.act(.editor(state.phase == .enhancing ? .cancelEnhancement : .enhance))
      case .review:
        openEditor(at: 0)
      }
    }

    private func handleCapture(_ owner: VoiceComposerView) {
      switch state.stage {
      case .preparing:
        owner.act(.capture(.cancelStart))
      case .recording:
        owner.act(.capture(.pause))
      case .idle, .reviewing:
        owner.act(.capture(.start))
      default:
        return
      }
    }
  }
#endif
