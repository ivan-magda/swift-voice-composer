#if os(macOS)
  import AppKit

  /// A native control that remains reachable with Tab even when full keyboard access is off.
  final class ComposerButton: NSButton {
    static let playbackFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    var onPress: (() -> Void)?
    private var pointer: NSTrackingArea?
    private var hovering = false

    override var isHidden: Bool {
      willSet {
        if newValue {
          yieldFocus()
        }
      }
    }

    override var isEnabled: Bool {
      willSet {
        if !newValue {
          yieldFocus()
        }
      }

      didSet {
        if !isEnabled && oldValue {
          resetResponse()
        }
      }
    }

    override func viewDidHide() {
      super.viewDidHide()
      resetResponse()
    }

    override var acceptsFirstResponder: Bool {
      isEnabled && !isHiddenOrHasHiddenAncestor
    }

    init(identifier: String) {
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

    override func updateTrackingAreas() {
      super.updateTrackingAreas()
      if let pointer {
        removeTrackingArea(pointer)
      }

      let area = NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
      pointer = area
      addTrackingArea(area)
    }

    override func mouseEntered(with event: NSEvent) {
      hovering = true
      respond(pressed: false)
    }

    override func mouseExited(with event: NSEvent) {
      hovering = false
      respond(pressed: false)
    }

    override func mouseDown(with event: NSEvent) {
      respond(pressed: true)
      super.mouseDown(with: event)
      respond(pressed: false, rebound: true)
    }

    func configure(
      _ symbol: String?,
      label: String,
      title: String = "",
      tint: NSColor? = nil
    ) {
      guard toolTip != label || self.title != title || bezelColor != tint else {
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
      image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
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

    func displayPlayback(_ state: ComposerState, time: String) {
      let symbol = state.isPlaying ? "pause.fill" : "play.fill"
      let label: ComposerLabel = state.isPlaying ? .stop : .play
      guard toolTip != label.title || title != time else {
        return
      }

      if toolTip != label.title {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        imagePosition = .imageLeading
        bezelStyle = .accessoryBarAction
        font = Self.playbackFont
        toolTip = label.title
        setAccessibilityLabel(label.title)
      }

      title = time
      setAccessibilityValue(time)
    }

    /// Looks the same for the length of a fade, but has no action and no identity.
    func departingCopy(withSymbol keepsSymbol: Bool) -> NSView {
      let copy = ComposerButton(identifier: "departing")
      copy.bezelStyle = bezelStyle
      copy.bezelColor = bezelColor
      if #available(macOS 26, *) {
        copy.tintProminence = tintProminence
      }

      copy.title = title
      copy.font = font
      copy.image = keepsSymbol ? image : nil
      copy.imagePosition = imagePosition
      copy.isEnabled = isEnabled
      copy.setAccessibilityElement(false)
      copy.frame = frame

      for case let glyph as CaptureGlyph in subviews {
        copy.addSubview(glyph.still())
      }

      return copy
    }
  }

  // MARK: - Press response

  extension ComposerButton {
    private func resetResponse() {
      hovering = false
      layer?.removeAnimation(forKey: "composerPress")
      layer?.transform = CATransform3DIdentity
    }

    private func respond(pressed: Bool, rebound: Bool = false) {
      guard isEnabled, let layer, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
        return
      }

      let from = layer.presentation()?.transform.m11 ?? layer.transform.m11
      let rest: CGFloat = hovering ? 1.036 : 1
      let target = pressed ? 0.91 : rest
      let values = rebound ? [from, target + 0.045, target] : [from, target]

      let transforms = values.map { layer.centeredScale($0) }

      CATransaction.begin()
      CATransaction.setDisableActions(true)
      layer.transform = layer.centeredScale(target)
      CATransaction.commit()

      let animation = CAKeyframeAnimation(keyPath: "transform")
      animation.values = transforms
      animation.duration = rebound ? 0.23 : 0.14
      animation.calculationMode = .cubic
      layer.add(animation, forKey: "composerPress")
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
    private let glyph = CaptureGlyph()
    let capture = ComposerButton(identifier: "capture")
    let remove = ComposerButton(identifier: "remove")
    let play = ComposerButton(identifier: "play")
    let submit = ComposerButton(identifier: "submit")
    let submitText = ComposerButton(identifier: "submitText")
    let restore = ComposerButton(identifier: "restore")
    let undoEnhancement = ComposerButton(identifier: "undoEnhancement")
    let enhance = ComposerButton(identifier: "enhance")
    let edit = ComposerButton(identifier: "review")

    init() {
      glyph.frame = capture.bounds
      capture.addSubview(glyph)
    }

    /// Room for the whole duration, so the digits can change during playback.
    func playWidth(for duration: TimeInterval) -> CGFloat {
      let digits = Waveform.time(duration) as NSString
      return ceil(digits.size(withAttributes: [.font: ComposerButton.playbackFont]).width) + 52
    }

    func layoutGlyph() {
      glyph.frame = capture.bounds
    }

    var all: [ComposerButton] {
      [capture, remove, play, submit, submitText, restore, undoEnhancement, enhance, edit]
    }

    func update(_ state: ComposerState, hasDelegate: Bool, offersEnhancement: Bool) {
      updateCapture(state)
      updateEditing(state, offersEnhancement: offersEnhancement)
      updateSubmission(state, hasDelegate: hasDelegate)

      remove.configure("trash", label: ComposerLabel.delete.title)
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
      var tint: NSColor? = state.configuration.theme.mainColor

      switch offer {
      case .cancel:
        symbol = "xmark"
      case .pause:
        symbol = nil
        tint = .systemRed
      case .resume:
        symbol = nil
        tint = nil
      default:
        symbol = "mic.fill"
      }

      capture.isEnabled = state.canCapture
      glyph.update(state)
      capture.configure(
        symbol,
        label: offer.title,
        title: state.mode == .audioOnly && state.stage == .idle ? offer.title : "",
        tint: tint
      )
    }

    private func updateEditing(_ state: ComposerState, offersEnhancement: Bool) {
      restore.isHidden = !state.canReturn
      restore.configure("waveform", label: ComposerLabel.restore.title)

      undoEnhancement.isHidden = !state.canUndoEnhancement
      undoEnhancement.configure(
        "arrow.uturn.backward",
        label: ComposerLabel.undoEnhancement.title
      )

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

      submit.isHidden = !state.showsPlayer && state.stage != .editing
      submit.isEnabled = hasDelegate && state.canSubmit(state.primaryFormat)
      submit.configure(
        symbol,
        label: state.actionTitle(for: state.primaryFormat),
        title: submitTitle(for: state),
        tint: state.configuration.theme.mainColor
      )

      submitText.isHidden = !direct
      submitText.isEnabled = hasDelegate && state.canSubmit(.text)
      submitText.configure(
        symbol,
        label: state.actionTitle(for: .text),
        title: ComposerLabel.text.title,
        tint: state.configuration.theme.mainColor
      )
    }

    private func submitTitle(for state: ComposerState) -> String {
      guard state.usesDirectActions else {
        return ""
      }

      if state.showsPlayer {
        return ComposerLabel.audio.title
      }

      let editsRecording = state.stage == .editing && state.voice != nil
      return editsRecording ? ComposerLabel.text.title : ""
    }
  }
#endif
