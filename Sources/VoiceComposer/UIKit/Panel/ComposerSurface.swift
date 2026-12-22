#if canImport(UIKit)
  import UIKit

  /// A single TextKit view stays in this hierarchy from the first word through editing.
  @MainActor
  final class ComposerSurface: UIView {
    weak var owner: VoiceComposerView?
    private(set) var state = ComposerState()
    // init(usingTextLayoutManager:) skips Swift property defaults. This one uses TextKit 2 too.
    let field = TranscriptField(frame: .zero, textContainer: nil)
    private(set) lazy var viewport = TranscriptViewport(field: field)
    let bubble = UIView()
    let glow = VoiceGlowView(frame: .zero)
    var revealHeight: CGFloat = 0
    let placeholder = UILabel()
    let track = RecordingTrack()
    let waves = RecordingWaves()
    let drop = ComposerDrop()
    let backdrop = CAGradientLayer()
    let status = InsetLabel()
    let actions = PanelButtons()
    let picker = UISegmentedControl(items: [ComposerLabel.text.title, ComposerLabel.audio.title])

    let submission = SubmissionFeedback()
    private let haptics = ComposerHaptics()
    private var applying = false
    var presented = false
    var focusAfterLayout = false
    var movement: UIViewPropertyAnimator?

    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .clear
      backdrop.locations = [0, 0.38, 1]
      layer.addSublayer(backdrop)
      configureField()
      configureActions()
      configureAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
      let hit = super.hitTest(point, with: event)
      return hit === self ? nil : hit
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      guard bounds.width > 0, bounds.height > 0 else {
        return
      }

      arrange()
      track.reanchor(in: self)
      submission.align()
      if focusAfterLayout && state.stage == .editing {
        focusAfterLayout = false
        field.becomeFirstResponder()
        field.scrollRangeToVisible(state.editor.selection)
      }
      presented = window != nil
    }

    func display(_ next: ComposerState) {
      let previous = state
      state = next
      if presented {
        haptics.update(next, from: previous)
      }
      if previous.configuration.theme != next.configuration.theme {
        tintColor = next.configuration.theme.mainColor
        field.theme = next.configuration.theme
      }
      updateEffects(next, from: previous)

      if previous.isPlaying && next.isPlaying && previous.position != next.position {
        track.update(next)
        return
      }

      if previous.stage == .recording && next.stage == .recording,
        previous.voice?.fragment == next.voice?.fragment,
        previous.voice?.recognition == next.voice?.recognition,
        previous.notice == next.notice, previous.voice?.duration != next.voice?.duration
      {
        track.update(next)
        return
      }

      applying = true
      defer { applying = false }
      submission.update(in: self, from: previous)
      let transition = PanelTransition(in: self, from: previous)
      updateField(previous)
      if previous.stage == .recording && next.showsPlayer {
        field.sweepAfterPause()
      }
      updateControls(previous)
      if previous.stage != state.stage {
        drop.stop()
      }

      setNeedsLayout()
      updateMotion(previous, transition: transition)
      announceChanges(previous)
      presented = window != nil && bounds.width > 0
    }
  }

  // MARK: - Setup

  extension ComposerSurface {
    private func configureField() {
      bubble.backgroundColor = .composerSurface
      bubble.layer.cornerCurve = .continuous
      bubble.layer.cornerRadius = PanelMetrics.cornerRadius
      bubble.layer.shadowOpacity = 0.1
      bubble.layer.shadowRadius = 7
      bubble.layer.shadowOffset = CGSize(width: 0, height: 2)
      addSubview(bubble)

      field.backgroundColor = .clear
      field.delegate = self
      field.font = .preferredFont(forTextStyle: .body)
      field.adjustsFontForContentSizeCategory = true
      field.textContainerInset = UIEdgeInsets(top: 12, left: 15, bottom: 12, right: 15)
      field.textContainer.lineFragmentPadding = 0
      field.alwaysBounceVertical = false
      field.accessibilityIdentifier = "voiceComposer.input"
      field.onTap = { [weak self] offset in
        self?.openEditor(offset)
      }
      bubble.addSubview(glow)
      bubble.addSubview(viewport)

      placeholder.font = .preferredFont(forTextStyle: .body)
      placeholder.adjustsFontForContentSizeCategory = true
      placeholder.textColor = .secondaryLabel
      placeholder.isAccessibilityElement = false
      placeholder.isUserInteractionEnabled = false
      bubble.addSubview(placeholder)

      status.font = .preferredFont(forTextStyle: .footnote)
      status.adjustsFontForContentSizeCategory = true
      status.numberOfLines = 0
      status.textAlignment = .center
      status.layer.cornerRadius = 13
      status.clipsToBounds = true
      status.accessibilityIdentifier = "voiceComposer.status"
      addSubview(status)
    }

    private func configureActions() {
      addSubview(track)
      track.onSeek = { [weak self] time in
        self?.owner?.act(.player(.seek(time)))
      }

      picker.accessibilityIdentifier = "voiceComposer.format"
      picker.addTarget(self, action: #selector(pickedFormat), for: .valueChanged)
      addSubview(picker)

      actions.install(in: self) { [weak self] role in
        self?.perform(role)
      }
    }

    private func configureAccessibility() {
      field.activateTranscript = { [weak self] in
        guard let self, state.canEdit else {
          return false
        }

        openEditor(0)
        return true
      }
    }
  }

  // MARK: - Rendering

  extension ComposerSurface {
    private func updateEffects(_ next: ComposerState, from previous: ComposerState) {
      glow.update(next)
      waves.update(
        around: actions.capture,
        in: self,
        level: next.voice?.loudness ?? 0,
        active: next.stage == .recording
      )
      field.processingSince = glow.sheenEpoch
      field.isListening = state.stage == .recording
      if previous.stage == .preparing && next.stage == .recording && previous.voice == nil {
        field.revealAfterRise()
      }

      if previous.editor.reveal == nil && next.editor.reveal != nil {
        revealHeight = bubble.bounds.height
      } else if next.editor.reveal == nil {
        revealHeight = 0
      }
    }

    private func updateField(_ previous: ComposerState) {
      let recording = state.showsRecorder
      let enteringEditor = previous.showsRecorder && state.stage == .editing
      let editable =
        !recording && !state.isOpening && state.submission == nil && state.allowsText
      if !state.editor.isComposing && field.markedTextRange != nil {
        field.unmarkText()
      }

      if !editable && field.isFirstResponder {
        field.resignFirstResponder()
      }

      if field.isEditable != editable {
        field.isEditable = editable
        field.isSelectable = editable
      }
      field.isUserInteractionEnabled = state.submission == nil
      field.isTranscript = recording
      field.accessibilityHint = state.canEdit ? ComposerLabel.edit.title : nil

      if !recording && state.editor.reveal != nil {
        revealSuggestion()
      } else if recording {
        field.showTranscript(
          state.voice?.transcript ?? "",
          provisional: state.voice?.recognition.isPending == true
        )
      } else if field.markedTextRange == nil && !state.editor.isComposing {
        field.showEditor(state.editor.text, selection: state.editor.selection)
      }

      focusAfterLayout = enteringEditor && state.editor.request == nil

      let input: ComposerLabel =
        state.configuration.submitAction == .save ? .notePlaceholder : .placeholder
      field.accessibilityLabel =
        state.voice?.recognition.isPending == true
        ? ComposerLabel.partial.title : input.title
      let prompt: ComposerLabel =
        state.isOpening ? .preparing : recording ? .listening : input
      placeholder.text = prompt.title
      if state.isOpening && !previous.isOpening && presented {
        placeholder.layer.add(.appearance(after: 0.25), forKey: "composerPreparing")
      }
      placeholder.isHidden = !field.text.isEmpty
      bubble.isHidden = state.mode == .audioOnly
    }

    private func revealSuggestion() {
      guard let reveal = state.editor.reveal else {
        return
      }

      field.showSuggestion(reveal) { [weak self] in
        self?.owner?.act(.editor(.revealed(reveal.id)))
      }
    }

    private func updateControls(_ previous: ComposerState) {
      let transitioning = previous.showsPlayer != state.showsPlayer
      if transitioning && presented && !UIAccessibility.isReduceMotionEnabled {
        if state.canReturn {
          track.scatter(in: self)
        } else if previous.canReturn && state.showsPlayer {
          track.assemble(in: self)
        }
      }

      track.isHidden = !state.showsTrack
      track.update(state)
      picker.isHidden = !state.showsPicker
      picker.isEnabled = state.phase == .reviewing
      picker.selectedSegmentIndex = state.selection == .audio ? 1 : 0

      actions.update(
        state,
        canReceive: owner?.delegate != nil,
        offersEnhancement: owner?.session.offersEnhancement == true,
        pending: state.submission == nil ? nil : submission.source
      )
      status.text = state.status?.title
      status.isHidden = state.status == nil
      status.textColor = .label
      status.backgroundColor = .secondarySystemBackground
    }

    private func announceChanges(_ previous: ComposerState) {
      guard presented, UIAccessibility.isVoiceOverRunning else {
        return
      }

      if state.stage == .reviewing && previous.stage != .reviewing {
        UIAccessibility.post(notification: .layoutChanged, argument: actions.play)
      }

      if state.isOpening && !previous.isOpening {
        UIAccessibility.post(
          notification: .announcement,
          argument: ComposerLabel.preparing.title
        )
      } else if let status = state.status, previous.status != status {
        UIAccessibility.post(notification: .announcement, argument: status.title)
      } else if previous.voice?.recognition.isPending == true && state.canEdit {
        UIAccessibility.post(notification: .announcement, argument: ComposerLabel.edit.title)
      }
    }
  }

  // MARK: - User input

  extension ComposerSurface: UITextViewDelegate {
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

    @objc private func pickedFormat() {
      UISelectionFeedbackGenerator().selectionChanged()
      owner?.act(.select(picker.selectedSegmentIndex == 1 ? .audio : .text))
    }

    private func openEditor(_ offset: Int) {
      owner?.act(.editor(.openEditor(offset)))
    }

    private func perform(_ role: PanelRole) {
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
        openEditor(0)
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
