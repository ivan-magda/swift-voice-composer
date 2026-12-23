#if os(macOS)
  import AppKit

  /// A native control that remains reachable with Tab even when full keyboard access is off.
  final class ComposerButton: NSButton {
    static let playbackFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    enum Style: Equatable {
      /// Stands on its own above the card.
      case standalone
      /// Carries the accent of the theme or the red of the recording.
      case prominent(NSColor)
      /// Stands on the card and shows its edge only under the pointer.
      case quiet
      case outlined
    }

    var onPress: (() -> Void)?
    private var style: Style?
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
      updateHighlight()
      respond(pressed: false)
    }

    override func mouseExited(with event: NSEvent) {
      hovering = false
      updateHighlight()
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
      style: Style = .standalone
    ) {
      guard toolTip != label || self.title != title || self.style != style else {
        return
      }

      self.style = style
      applyBezel(style)
      self.title = title
      image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
      imagePosition = title.isEmpty ? .imageOnly : .imageLeading
      toolTip = label
      setAccessibilityLabel(label)
    }

    private func applyBezel(_ style: Style) {
      isBordered = style != .quiet
      contentTintColor = isBordered ? nil : .labelColor
      updateHighlight()

      var tint: NSColor?
      if case .prominent(let color) = style {
        tint = color
      }

      let glass = !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
      if style == .outlined {
        bezelStyle = .accessoryBarAction
      } else if #available(macOS 26, *), glass {
        bezelStyle = .glass
      } else {
        bezelStyle = .flexiblePush
      }

      if #available(macOS 26, *) {
        tintProminence = tint == nil ? .none : .primary
      }

      bezelColor = tint
    }

    /// A borderless button on the card shows its extent under the pointer.
    private func updateHighlight() {
      let highlighted = hovering && isEnabled && !isBordered
      layer?.cornerRadius = bounds.height / 2
      effectiveAppearance.performAsCurrentDrawingAppearance {
        let fill = NSColor.labelColor.withAlphaComponent(0.08).cgColor
        layer?.backgroundColor = highlighted ? fill : nil
      }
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
      guard toolTip != label.title || title != "\u{2009}" + time else {
        return
      }

      if toolTip != label.title {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        imagePosition = .imageLeading
        isBordered = false
        contentTintColor = .labelColor
        font = Self.playbackFont
        toolTip = label.title
        setAccessibilityLabel(label.title)
      }

      // A narrow space keeps the symbol away from the digits.
      title = "\u{2009}" + time
      setAccessibilityValue(time)
    }

    /// Looks the same for the length of a fade, but has no action and no identity.
    func departingCopy(withSymbol keepsSymbol: Bool) -> NSView {
      let copy = ComposerButton(identifier: "departing")
      copy.bezelStyle = bezelStyle
      copy.bezelColor = bezelColor
      copy.isBordered = isBordered
      copy.contentTintColor = contentTintColor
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
      updateHighlight()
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
    let submitText = ComposerButton(identifier: "submitText")
    let submitAudio = ComposerButton(identifier: "submitAudio")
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
      return ceil(digits.size(withAttributes: [.font: ComposerButton.playbackFont]).width) + 34
    }

    func layoutGlyph() {
      glyph.frame = capture.bounds
    }

    var all: [ComposerButton] {
      [capture, remove, play, submitText, submitAudio, restore, undoEnhancement, enhance, edit]
    }

    func update(_ state: ComposerState, hasDelegate: Bool, offersEnhancement: Bool) {
      updateCapture(state)
      updateEditing(state, offersEnhancement: offersEnhancement)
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
        style = .prominent(.systemRed)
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
            : .outlined
        )
      }
    }
  }
#endif
