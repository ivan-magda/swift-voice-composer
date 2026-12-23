#if os(macOS)
  import AppKit

  // MARK: - Input

  extension ComposerSurface: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
      acceptInput()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
      if field.string == state.editor.text && field.selectedRange() != state.editor.selection {
        acceptInput()
      }
    }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool {
      switch command {
      case #selector(NSResponder.insertTab(_:)):
        window?.selectNextKeyView(field)
      case #selector(NSResponder.insertBacktab(_:)):
        window?.selectPreviousKeyView(field)
      default:
        return false
      }

      return true
    }

    func acceptInput() {
      guard !applying && !state.showsRecorder && field.isEditable else {
        return
      }

      let edit = EditorEvent.edit(
        field.string,
        selection: field.selectedRange(),
        composing: field.hasMarkedText()
      )
      owner?.act(.editor(edit))
    }

    func capture() {
      switch state.stage {
      case .preparing:
        owner?.act(.capture(.cancelStart))
      case .recording:
        owner?.act(.capture(.pause))
      case .idle, .reviewing:
        owner?.act(.capture(.start))
      default:
        return
      }
    }

    @objc func seek() {
      owner?.act(.player(.seek(position: track.doubleValue)))
    }

    @objc func selectFormat() {
      owner?.act(.select(picker.selectedSegment == 1 ? .audio : .text))
    }
  }
#endif
