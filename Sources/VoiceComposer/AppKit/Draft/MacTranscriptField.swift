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

    var theme = VoiceComposerTheme.accent {
      didSet {
        if theme != oldValue {
          motion.refreshAppearance()
          setInsertionPointHidden(insertionPointColor == .clear)
        }
      }
    }

    lazy var motion = TranscriptMotion(field: self)

    var plainText: String { string }
    var inkLayer: CALayer? { layer }

    var animatesInk: Bool {
      window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor
        && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        && !NSWorkspace.shared.isVoiceOverEnabled
    }

    override func layout() {
      super.layout()
      effectiveAppearance.performAsCurrentDrawingAppearance {
        motion.updateGeometry()
      }
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()

      let center = NotificationCenter.default
      let event = NSWindow.didChangeOcclusionStateNotification
      center.removeObserver(self, name: event, object: nil)

      if let window {
        center.addObserver(
          self,
          selector: #selector(appearanceChanged),
          name: event,
          object: window
        )
      } else {
        cancelReveal()
      }
    }

    func prepare() {
      wantsLayer = true

      NSWorkspace.shared.notificationCenter.addObserver(
        self,
        selector: #selector(appearanceChanged),
        name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
        object: nil
      )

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
        motion.finishSuggestion()
        super.mouseDown(with: event)
      }
    }

    override func keyDown(with event: NSEvent) {
      motion.finishSuggestion()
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
        return max(PanelMetrics.control, fittingSize.height)
      }

      manager.ensureLayout(for: manager.documentRange)
      let used = ceil(manager.usageBoundsForTextContainer.height)
      return max(PanelMetrics.control, used + textContainerInset.height * 2)
    }

    func display(_ text: String, selection: NSRange, returning: Bool) {
      motion.showEditor(text, returning: returning)

      if selectedRange() != selection, NSMaxRange(selection) <= text.utf16.count {
        setSelectedRange(selection)
      }
    }

    func displayTranscript(_ text: String, provisional: Bool) {
      motion.showTranscript(text, provisional: provisional)
    }

    func displaySuggestion(_ suggestion: Suggestion, completion: @escaping () -> Void) {
      motion.showSuggestion(suggestion, completion: completion)
    }

    func showBeginning() {
      scroll(.zero)
    }

    func scheduleLayout() {
      needsLayout = true
    }

    func setInsertionPointHidden(_ hidden: Bool) {
      let visible = theme.tint == nil ? .textColor : theme.mainColor
      insertionPointColor = hidden ? .clear : visible
    }

    func replaceValue(_ text: String) {
      guard string != text else {
        return
      }

      reset(text)
    }
  }

  // MARK: - Native editing

  extension TranscriptField {
    @objc private func appearanceChanged() {
      motion.refreshAppearance()
    }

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
  }
#endif
