#if os(macOS)
  import AppKit

  final class PanelCard: NSView {
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      layer?.cornerCurve = .continuous
      layer?.cornerRadius = PanelMetrics.cornerRadius
      layer?.shadowOpacity = 0.075
      layer?.shadowOffset = CGSize(width: 0, height: -1)
      layer?.shadowRadius = 5
      updateColors()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      updateColors()
    }
  }

  // MARK: - Colors

  extension PanelCard {
    private func updateColors() {
      effectiveAppearance.performAsCurrentDrawingAppearance {
        layer?.backgroundColor = NSColor.textBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth =
          NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 1.5 : 0.75
      }
    }
  }

  /// A transparent group inside the card, laid out from its top.
  class PanelGroup: NSView {
    override var isFlipped: Bool { true }
  }

  /// Draws between the card and its buttons, and never takes a click.
  class PanelBackground: PanelGroup {
    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(frame:)")
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      nil
    }
  }
#endif
