#if canImport(UIKit)
  import UIKit

  @MainActor
  final class TranscriptField: UITextView {
    var onTap: ((Int) -> Void)?
    var activateTranscript: (() -> Bool)?
    lazy var motion = TranscriptMotion(self)

    var isTranscript = false {
      didSet {
        transcriptTap.isEnabled = isTranscript
      }
    }

    private var followTail = false
    private var holdsBeginning = false
    private lazy var transcriptTap: UITapGestureRecognizer = {
      let recognizer = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
      addGestureRecognizer(recognizer)
      return recognizer
    }()

    /// A focused text view scrolls to its caret some time after the text changes. The words
    /// of an improvement arrive from the first line, so only the user may leave it then.
    override var contentOffset: CGPoint {
      get { super.contentOffset }
      set {
        let scrolls = isDragging || isDecelerating
        super.contentOffset = holdsBeginning && !scrolls ? .zero : newValue
      }
    }

    var animatesInk: Bool {
      window != nil && window?.windowScene?.activationState != .background
        && !isHidden && !UIAccessibility.isReduceMotionEnabled
        && !UIAccessibility.isVoiceOverRunning
    }

    var plainText: String { text }
    var inkLayer: CALayer? { layer }
    var theme = VoiceComposerTheme.accent {
      didSet {
        if theme != oldValue {
          motion.refreshAppearance()
        }
      }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      updateObservers()
      if window == nil {
        cancelReveal()
      } else {
        motion.refreshAppearance()
      }
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      motion.updateGeometry()
    }

    override func accessibilityActivate() -> Bool {
      if isTranscript {
        return activateTranscript?() ?? false
      }
      motion.finishSuggestion()
      return super.accessibilityActivate()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
      motion.finishSuggestion()
      super.touchesBegan(touches, with: event)
    }

    override func insertText(_ text: String) {
      motion.finishSuggestion()
      super.insertText(text)
    }

    override func deleteBackward() {
      motion.finishSuggestion()
      super.deleteBackward()
    }
  }

  // MARK: - Presentation

  extension TranscriptField {
    func showTranscript(_ words: String, provisional: Bool) {
      if text != words {
        followTail = contentOffset.y + bounds.height >= contentSize.height - 20
      }

      motion.showTranscript(words, provisional: provisional)
    }

    /// Returns how far the lines moved, so the card can carry them there.
    func followTailIfNeeded() -> CGFloat {
      guard followTail && !text.isEmpty else {
        return 0
      }

      followTail = false
      layoutIfNeeded()
      let start = contentOffset.y
      let end = max(0, contentSize.height - bounds.height)
      setContentOffset(CGPoint(x: 0, y: end), animated: false)
      return end - start
    }

    func showEditor(_ value: String, selection: NSRange, returning: Bool) {
      let replaces = text != value
      motion.showEditor(value, returning: returning)
      if selectedRange != selection, NSMaxRange(selection) <= value.utf16.count {
        selectedRange = selection
      }

      // Scrolling to the caret alone would cut the last line at the edge of the card.
      if replaces && isFirstResponder && selection.location == value.utf16.count {
        followTail = true
      }
    }

    func showSuggestion(_ suggestion: Suggestion, completion: @escaping () -> Void) {
      motion.showSuggestion(suggestion, completion: completion)
    }

    func showBeginning() {
      holdsBeginning = true
      contentOffset = .zero
    }

    func scheduleLayout() {
      setNeedsLayout()
    }

    func hideInsertionPoint(_ hide: Bool) {
      holdsBeginning = holdsBeginning && hide
      // Clearing the override returns the field to the panel's color, even after it changed.
      tintColor = hide ? .clear : nil
    }

    func replaceValue(_ value: String) {
      guard value != text else {
        return
      }

      // UIKit stores typing ranges against the old string. Clear this field's stack only.
      if let undoManager, undoManager !== next?.undoManager {
        undoManager.removeAllActions()
      }
      text = value
      textColor = .label
    }
  }

  // MARK: - Visibility

  extension TranscriptField {
    private func updateObservers() {
      let notifications = NotificationCenter.default
      for event in [
        UIScene.didEnterBackgroundNotification,
        UIScene.didActivateNotification,
        UIAccessibility.reduceMotionStatusDidChangeNotification,
        UIAccessibility.voiceOverStatusDidChangeNotification,
      ] {
        notifications.removeObserver(self, name: event, object: nil)
        if window != nil {
          notifications.addObserver(
            self,
            selector: #selector(appearanceChanged),
            name: event,
            object: nil
          )
        }
      }
    }

    @objc private func appearanceChanged() {
      motion.refreshAppearance()
    }
  }

  // MARK: - Hit testing

  extension TranscriptField {
    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
      let point = recognizer.location(in: self)
      guard let caret = closestPosition(to: point) else {
        return
      }

      onTap?(offset(from: beginningOfDocument, to: caret))
    }
  }
#endif
