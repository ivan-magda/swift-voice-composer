#if canImport(UIKit)
  import UIKit

  @MainActor
  final class TranscriptField: UITextView {
    var onTap: ((Int) -> Void)?
    var activateTranscript: (() -> Bool)?

    var isTranscript = false {
      didSet {
        transcriptTap.isEnabled = isTranscript
      }
    }

    private var reveal: CADisplayLink?
    private var tick: ((CFTimeInterval) -> Void)?
    private var suggestionID: UUID?
    private var provisional = false
    private var followTail = false
    private lazy var transcriptTap: UITapGestureRecognizer = {
      let recognizer = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
      addGestureRecognizer(recognizer)
      return recognizer
    }()

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil {
        endAnimation()
        suggestionID = nil
        textColor = .label
      }
    }

    override func accessibilityActivate() -> Bool {
      if isTranscript {
        return activateTranscript?() ?? false
      }
      return super.accessibilityActivate()
    }

    func showTranscript(_ words: String, provisional: Bool) {
      guard text != words || self.provisional != provisional || suggestionID != nil else {
        return
      }

      followTail = contentOffset.y + bounds.height >= contentSize.height - 20 || !self.provisional
      self.provisional = provisional
      suggestionID = nil
      let plan = WordReveal(replacing: text, with: words, suggestion: false)
      apply(words, plan: plan, completion: {})
    }

    func followTailIfNeeded() {
      guard followTail && !text.isEmpty else {
        return
      }

      followTail = false
      layoutIfNeeded()
      setContentOffset(
        CGPoint(x: 0, y: max(0, contentSize.height - bounds.height)),
        animated: false
      )
    }

    func showEditor(_ value: String, selection: NSRange) {
      if suggestionID != nil || reveal != nil || provisional || text != value {
        endAnimation()
        suggestionID = nil
        provisional = false
        resetTypingHistory()
        text = value
        textColor = .label
        tintColor = nil
      }

      if selectedRange != selection, NSMaxRange(selection) <= value.utf16.count {
        selectedRange = selection
      }
    }

    func showSuggestion(_ suggestion: Suggestion, completion: @escaping () -> Void) {
      guard suggestionID != suggestion.id else {
        return
      }

      suggestionID = suggestion.id
      provisional = false
      tintColor = .clear
      let plan = WordReveal(replacing: text, with: suggestion.text, suggestion: true)
      apply(suggestion.text, plan: plan, completion: completion)
    }
  }

  // MARK: - Words

  extension TranscriptField {
    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
      let point = recognizer.location(in: self)
      guard let caret = closestPosition(to: point) else {
        return
      }

      onTap?(offset(from: beginningOfDocument, to: caret))
    }

    private func resetTypingHistory() {
      // UIKit stores typing ranges against the old string. Only clear this field's undo stack.
      if let undoManager, undoManager !== next?.undoManager {
        undoManager.removeAllActions()
      }
    }

    private func apply(_ value: String, plan: WordReveal, completion: @escaping () -> Void) {
      endAnimation()
      resetTypingHistory()
      text = value
      textColor = .label
      guard !plan.ranges.isEmpty, !UIAccessibility.isReduceMotionEnabled,
        !UIAccessibility.isVoiceOverRunning
      else {
        completion()
        return
      }

      shade(plan, at: 0)
      let start = CACurrentMediaTime()
      tick = { [weak self] now in
        let elapsed = now - start
        self?.shade(plan, at: elapsed)
        if elapsed >= plan.duration {
          self?.endAnimation()
          completion()
        }
      }

      let link = CADisplayLink(target: self, selector: #selector(advance(_:)))
      link.add(to: .main, forMode: .common)
      reveal = link
    }

    @objc private func advance(_ link: CADisplayLink) {
      tick?(link.targetTimestamp)
    }

    private func endAnimation() {
      reveal?.invalidate()
      reveal = nil
      tick = nil
    }

    private func shade(_ plan: WordReveal, at time: TimeInterval) {
      textStorage.beginEditing()
      defer { textStorage.endEditing() }
      for (index, range) in plan.ranges.enumerated() {
        guard NSMaxRange(range) <= textStorage.length else {
          return
        }

        let progress = max(0, min(1, (time - Double(index) * plan.interval) / 0.21))
        let amount = 1 - pow(1 - progress, 3)
        let isLast = index == plan.ranges.count - 1
        let color: UIColor = provisional && isLast ? .secondaryLabel : .label
        let resolved = color.resolvedColor(with: traitCollection)
        let ink = amount == 1 ? color : resolved.withAlphaComponent(amount * resolved.cgColor.alpha)
        textStorage.addAttributes(
          [
            .foregroundColor: ink,
            .baselineOffset: -3 * (1 - amount),
          ],
          range: range
        )
      }
    }
  }
#endif
