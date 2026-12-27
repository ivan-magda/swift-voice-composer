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
    let backdrop = PanelBackdrop()
    let status = InsetLabel()
    private let statusSheen = StatusSheen()
    let actions = PanelButtons()

    /// Without text the whole field starts a recording, not only its microphone.
    private let startTap = UITapGestureRecognizer()
    let submission = SubmissionFeedback()
    private let haptics = ComposerHaptics()
    /// True while the panel itself changes the field, so no edit is reported back.
    private(set) var applying = false
    var presented = false
    var focusAfterLayout = false
    var isMeasuring = false
    /// The height of the last layout, or how far below the top the panel stands.
    var standingHeight: CGFloat = 0
    var keyboardTiming: KeyboardTiming?
    var movement: UIViewPropertyAnimator?

    override init(frame: CGRect) {
      super.init(frame: frame)
      backgroundColor = .clear
      addSubview(backdrop)
      configureField()
      configurePlaceholder()
      configureStatus()
      configureActions()
      configureAccessibility()
      observeAppearance()
      observeKeyboard()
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

      followBottomEdge()
      if actions.showsTitles != showsSubmitTitles {
        updateControls(from: state)
      }

      arrange()
      updateSheen()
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

      if onlyAudioProgress(from: previous) {
        track.update(next)
        return
      }

      applying = true
      defer { applying = false }

      submission.update(in: self, from: previous)
      let transition = PanelTransition(in: self, from: previous)

      updateField(from: previous)
      if previous.stage == .recording && next.showsPlayer {
        field.sweepAfterPause()
      }

      updateControls(from: previous)
      releaseFocusIfIdle()
      if previous.stage != state.stage {
        drop.stop()
      }

      setNeedsLayout()
      updateMotion(from: previous, transition: transition)
      announceChanges(from: previous)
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
        self?.openEditor(at: offset)
      }

      startTap.addTarget(self, action: #selector(startRecording))
      bubble.addGestureRecognizer(startTap)
      bubble.addSubview(glow)
      bubble.addSubview(viewport)
    }

    private func configurePlaceholder() {
      placeholder.font = .preferredFont(forTextStyle: .body)
      placeholder.adjustsFontForContentSizeCategory = true
      placeholder.textColor = .secondaryLabel
      placeholder.isAccessibilityElement = false
      placeholder.isUserInteractionEnabled = false
      bubble.addSubview(placeholder)
    }

    private func configureStatus() {
      // The percent grows without moving the words beside it.
      status.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
        for: .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
      )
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
        self?.owner?.act(.player(.seek(position: time)))
      }

      actions.install(in: self) { [weak self] role in
        self?.perform(role)
      }
    }

    private func configureAccessibility() {
      field.activateTranscript = { [weak self] in
        guard let self, state.canEdit else {
          return false
        }

        openEditor(at: 0)
        return true
      }
    }
  }

  // MARK: - Rendering

  extension ComposerSurface {
    private func onlyAudioProgress(from previous: ComposerState) -> Bool {
      if previous.isPlaying && state.isPlaying && previous.position != state.position {
        return true
      }

      return previous.stage == .recording && state.stage == .recording
        && previous.voice?.fragment == state.voice?.fragment
        && previous.voice?.recognition == state.voice?.recognition
        && previous.notice == state.notice
        && previous.voice?.duration != state.voice?.duration
    }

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

    private func updateField(from previous: ComposerState) {
      let recording = state.showsRecorder
      let enteringEditor = previous.showsRecorder && state.stage == .editing
      let editable = !recording && !state.isOpening && state.allowsText

      if !state.editor.isComposing && field.markedTextRange != nil {
        field.unmarkText()
      }

      if !editable && field.isFirstResponder {
        dismissKeyboard()
      }

      if field.isEditable != editable {
        field.isEditable = editable
        field.isSelectable = editable
      }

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
        field.showEditor(
          state.editor.text,
          selection: state.editor.selection,
          returning: previous.canUndoEnhancement && !state.canUndoEnhancement
        )
      }

      focusAfterLayout = enteringEditor && state.editor.request == nil
      updatePrompt(from: previous)
      bubble.isHidden = !state.showsCard
      startTap.isEnabled = state.mode == .audioOnly && state.canStart
      viewport.isHidden = state.mode == .audioOnly
    }

    private func updatePrompt(from previous: ComposerState) {
      let provisional = state.voice?.recognition.isPending == true
      let label = provisional ? ComposerLabel.partial : state.inputLabel

      field.accessibilityLabel = label.title
      placeholder.text = state.prompt.title
      field.placeholder = state.prompt.title

      if state.isOpening && !previous.isOpening && presented {
        placeholder.layer.add(.appearance(after: 0.25), forKey: "composerPreparing")
      }

      placeholder.isHidden = !field.text.isEmpty
    }

    private func revealSuggestion() {
      guard let reveal = state.editor.reveal else {
        return
      }

      field.showSuggestion(reveal) { [weak self] in
        self?.owner?.act(.editor(.revealed(id: reveal.id)))
      }
    }

    func updateControls(from previous: ComposerState) {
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

      actions.showsTitles = showsSubmitTitles
      actions.update(
        state,
        textSize: traitCollection.preferredContentSizeCategory,
        canReceive: owner?.delegate != nil,
        offersEnhancement: owner?.session.offersEnhancement == true,
        pending: state.submission == nil ? nil : submission.source
      )

      updateStatus(from: previous)
    }

    private func updateStatus(from previous: ComposerState) {
      if presented, let last = previous.status, let next = state.status, last != next {
        dissolveStatus()
      }

      status.text = state.statusText
      status.isHidden = state.status == nil
      status.textColor = .label
      status.backgroundColor = .secondarySystemBackground
      status.accessibilityTraits =
        state.status == .downloading ? [.staticText, .updatesFrequently] : .staticText
    }

    /// Call before the text changes. The old pill has its own width, so a copy of it fades out.
    private func dissolveStatus() {
      let shown = status.layer.presentation() ?? status.layer
      status.layer.add(.appearance(), forKey: "composerEntrance")

      guard !UIAccessibility.isReduceMotionEnabled,
        let copy = status.snapshotView(afterScreenUpdates: false)
      else {
        return
      }

      copy.frame = shown.frame
      copy.alpha = CGFloat(shown.opacity)
      copy.accessibilityElementsHidden = true
      insertSubview(copy, aboveSubview: status)

      UIView.animate(withDuration: 0.18, delay: 0, options: .curveEaseOut) {
        copy.alpha = 0
      } completion: { _ in
        copy.removeFromSuperview()
      }
    }

    private func updateSheen() {
      guard state.animatesStatus, !UIAccessibility.isReduceMotionEnabled, let text = status.text
      else {
        statusSheen.stop()
        return
      }

      statusSheen.shine(
        over: text,
        in: status.layer,
        light: state.configuration.theme.palette(for: status),
        draw: status.textBitmap
      )
    }
  }
#endif
