#if os(macOS)
  import AppKit

  /// The same text system renders the live transcript and receives the first edit.
  final class TranscriptField: NSTextView {
    var onOpen: ((Int) -> Void)?
    var onInputChange: (() -> Void)?
    var isTranscript = false
    var placeholder = "" {
      didSet { needsDisplay = true }
    }

    // An edit in the host document must never undo a replacement of this draft.
    private let draftUndo = UndoManager()
    override var undoManager: UndoManager? { draftUndo }

    private var revealTask: Task<Void, Never>?
    private var completion: (() -> Void)?
    private var suggestionID: UUID?
    private var provisional = false
    private var styled = false

    func prepare() {
      isRichText = false
      allowsUndo = true
      isHorizontallyResizable = false
      isVerticallyResizable = true
      drawsBackground = false
      font = .systemFont(ofSize: 15)
      textContainerInset = NSSize(width: 12, height: 8)
      textContainer?.lineFragmentPadding = 0
      textContainer?.widthTracksTextView = true
      textContainer?.heightTracksTextView = false
      textContainer?.size = NSSize(width: 1, height: CGFloat.greatestFiniteMagnitude)
      maxSize = NSSize(
        width: CGFloat.greatestFiniteMagnitude,
        height: CGFloat.greatestFiniteMagnitude
      )
      setAccessibilityIdentifier("voiceComposer.input")
      for name in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
        NotificationCenter.default.addObserver(
          self,
          selector: #selector(historyChanged),
          name: name,
          object: draftUndo
        )
      }
    }

    override func draw(_ dirtyRect: NSRect) {
      super.draw(dirtyRect)
      if string.isEmpty, let font {
        let bounds = self.bounds.insetBy(
          dx: textContainerInset.width,
          dy: textContainerInset.height
        )
        (placeholder as NSString).draw(
          in: bounds,
          withAttributes: [.font: font, .foregroundColor: NSColor.placeholderTextColor]
        )
      }
    }

    override func mouseDown(with event: NSEvent) {
      if isTranscript {
        let point = convert(event.locationInWindow, from: nil)
        onOpen?(characterIndexForInsertion(at: point))
      } else {
        finishSuggestion()
        super.mouseDown(with: event)
      }
    }

    override func keyDown(with event: NSEvent) {
      finishSuggestion()
      super.keyDown(with: event)
    }

    override func setMarkedText(
      _ text: Any,
      selectedRange: NSRange,
      replacementRange: NSRange
    ) {
      super.setMarkedText(text, selectedRange: selectedRange, replacementRange: replacementRange)
      onInputChange?()
    }

    override func unmarkText() {
      let wasMarked = hasMarkedText()
      super.unmarkText()
      if wasMarked {
        onInputChange?()
      }
    }

    func measure(width: CGFloat) -> CGFloat {
      if frame.width != width {
        setFrameSize(NSSize(width: width, height: frame.height))
      }
      guard let manager = textLayoutManager else {
        return max(36, fittingSize.height)
      }

      manager.ensureLayout(for: manager.documentRange)
      let used = ceil(manager.usageBoundsForTextContainer.height)
      return max(36, used + textContainerInset.height * 2)
    }

    func display(_ text: String, selection: NSRange) {
      if string != text || styled {
        cancelReveal()
        reset(text)
        styled = false
        provisional = false
      }

      if selectedRange() != selection, NSMaxRange(selection) <= text.utf16.count {
        setSelectedRange(selection)
      }
    }

    func displayTranscript(_ text: String, provisional: Bool) {
      guard text != string || self.provisional != provisional || suggestionID != nil else {
        return
      }

      self.provisional = provisional
      let plan = WordReveal(replacing: string, with: text, suggestion: false)
      cancelReveal()
      reveal(text, plan: plan)
    }

    func displaySuggestion(_ suggestion: Suggestion, completion: @escaping () -> Void) {
      guard suggestionID != suggestion.id else {
        return
      }

      cancelReveal()
      self.completion = completion
      suggestionID = suggestion.id
      provisional = false
      let plan = WordReveal(replacing: string, with: suggestion.text, suggestion: true)
      reveal(suggestion.text, plan: plan)
    }

    func cancelReveal() {
      revealTask?.cancel()
      revealTask = nil
      completion = nil
      suggestionID = nil
      insertionPointColor = .textColor
    }
  }

  // MARK: - Word animation

  extension TranscriptField {
    @objc private func historyChanged() {
      onInputChange?()
    }

    private func reset(_ text: String) {
      // NSTextView stores undo ranges against the previous contents. Those ranges
      // become invalid when recognition, enhancement or the host replaces the text.
      breakUndoCoalescing()
      draftUndo.removeAllActions()

      let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 15),
        .foregroundColor: NSColor.textColor,
      ]

      textStorage?.setAttributedString(NSAttributedString(string: text, attributes: attributes))
      typingAttributes = attributes
    }

    private func reveal(_ value: String, plan: WordReveal) {
      reset(value)
      styled = true
      let workspace = NSWorkspace.shared
      guard !workspace.accessibilityDisplayShouldReduceMotion,
        !workspace.isVoiceOverEnabled, !plan.ranges.isEmpty
      else {
        finishSuggestion()
        return
      }

      insertionPointColor = .clear
      shade(plan, at: 0)
      let start = CACurrentMediaTime()
      revealTask = Task { [weak self] in
        while !Task.isCancelled, let self {
          let elapsed = CACurrentMediaTime() - start
          shade(plan, at: elapsed)
          if elapsed >= plan.duration {
            finishSuggestion()
            break
          }

          try? await Task.sleep(for: .milliseconds(16))
        }
      }
    }

    private func finishSuggestion() {
      guard let completion else {
        return
      }

      cancelReveal()
      completion()
    }

    private func shade(_ plan: WordReveal, at time: TimeInterval) {
      guard let storage = textStorage else {
        return
      }

      effectiveAppearance.performAsCurrentDrawingAppearance {
        storage.beginEditing()
        defer { storage.endEditing() }
        for (index, range) in plan.ranges.enumerated() where NSMaxRange(range) <= storage.length {
          let step = (time - Double(index) * plan.interval) / 0.21
          let opacity = 1 - pow(1 - min(1, max(0, step)), 3)
          let last = provisional && index == plan.ranges.count - 1
          let ink: NSColor = last ? .secondaryLabelColor : .textColor
          // Keep the final color dynamic when this window switches appearance.
          let color = opacity == 1 ? ink : ink.withAlphaComponent(ink.alphaComponent * opacity)
          storage.addAttribute(.foregroundColor, value: color, range: range)
        }
      }
    }
  }
#endif
