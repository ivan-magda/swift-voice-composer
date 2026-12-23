#if os(macOS)
  import AppKit

  /// Clips the text to the card while the card is still growing toward a new line.
  /// The text itself is laid out once, at its final size.
  final class TranscriptViewport: NSScrollView {
    private let field: TranscriptField
    private let fade = ScrollFade()
    private var followsTail = false

    init(field: TranscriptField) {
      self.field = field
      super.init(frame: .zero)
      drawsBackground = false
      borderType = .noBorder
      hasVerticalScroller = false
      automaticallyAdjustsContentInsets = false
      documentView = field
      wantsLayer = true
      layer?.masksToBounds = true
      layer?.cornerRadius = PanelMetrics.cornerRadius
      layer?.cornerCurve = .continuous

      contentView.postsBoundsChangedNotifications = true
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(updateFade),
        name: NSView.boundsDidChangeNotification,
        object: contentView
      )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
      fatalError("Use init(field:)")
    }

    /// New words pull the text along only if the reader has not scrolled back.
    func prepareForWords() {
      followsTail = documentVisibleRect.maxY >= field.bounds.height - 16
    }

    func followTailIfNeeded() {
      defer { updateFade() }
      guard followsTail else {
        return
      }

      followsTail = false
      let start = documentVisibleRect.minY
      // The last line keeps its padding below.
      field.scroll(NSPoint(x: 0, y: max(0, field.frame.height - bounds.height)))

      let distance = documentVisibleRect.minY - start
      // Arriving words and the caret are drawn beside the field, inside the clip view.
      if distance > 0 && field.animatesInk, let lines = contentView.layer {
        ScrollFade.slide(lines, by: distance)
      }
    }
  }

  // MARK: - Edge fade

  extension TranscriptViewport {
    @objc private func updateFade() {
      guard let layer else {
        return
      }

      let visible = documentVisibleRect
      fade.update(
        layer,
        size: bounds.size,
        above: visible.minY,
        below: field.frame.height - visible.maxY,
        edge: field.textContainerInset.width
      )
    }
  }
#endif
