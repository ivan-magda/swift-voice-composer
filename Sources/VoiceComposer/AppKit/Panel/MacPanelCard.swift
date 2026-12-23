#if os(macOS)
  import AppKit

  final class PanelCard: NSView {
    override var isFlipped: Bool { true }

    var playerColor = NSColor.controlAccentColor {
      didSet {
        if oldValue != playerColor {
          updateColors()
        }
      }
    }

    var isPlayer = false {
      didSet {
        guard oldValue != isPlayer else {
          return
        }

        let previous = layer?.presentation()?.backgroundColor ?? layer?.backgroundColor
        updateColors()
        fadeColor(from: previous)
      }
    }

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
        let background: NSColor = isPlayer ? playerColor : .textBackgroundColor
        layer?.backgroundColor = background.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        layer?.borderWidth =
          NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 1.5 : 0.75
      }
    }

    private func fadeColor(from previous: CGColor?) {
      guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
        return
      }

      let fade = CABasicAnimation(keyPath: "backgroundColor")
      fade.fromValue = previous
      fade.toValue = layer?.backgroundColor
      fade.duration = 0.27
      layer?.add(fade, forKey: "playerTint")
    }
  }
#endif
