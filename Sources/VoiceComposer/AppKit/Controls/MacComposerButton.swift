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

    private struct Look: Equatable {
      let label: String
      let title: String
      let style: Style
    }

    var onPress: (() -> Void)?
    private var look: Look?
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
      style: Style = .standalone,
      shortcut: String? = nil
    ) {
      let next = Look(label: label, title: title, style: style)
      guard look != next else {
        return
      }

      look = next
      applyBezel(style)
      self.title = title
      image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }
      imagePosition = title.isEmpty ? .imageOnly : .imageLeading
      toolTip = [label, shortcut].compactMap { $0 }.joined(separator: "  ")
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
        image = Self.playbackSymbol(symbol)
        imagePosition = .imageLeading
        imageHugsTitle = true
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

    /// Play and pause differ in width. On a common canvas they don't move the digits.
    static func playbackSymbol(_ name: String, color: NSColor = .black) -> NSImage? {
      let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(paletteColors: [color]))
      guard let symbol else {
        return nil
      }

      let canvas = NSImage(size: NSSize(width: 14, height: 16), flipped: false) { rect in
        let origin = NSPoint(
          x: rect.midX - symbol.size.width / 2,
          y: rect.midY - symbol.size.height / 2
        )
        symbol.draw(in: NSRect(origin: origin, size: symbol.size))
        return true
      }
      canvas.isTemplate = color == .black
      return canvas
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
      copy.imageHugsTitle = imageHugsTitle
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
#endif
