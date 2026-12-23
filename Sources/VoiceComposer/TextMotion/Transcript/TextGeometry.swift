import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
  typealias InkColor = NSColor
  typealias InkFont = NSFont
#else
  import UIKit
  typealias InkColor = UIColor
  typealias InkFont = UIFont
#endif

@MainActor
struct TextGeometry {
  let manager: NSTextLayoutManager
  let viewport: CGRect
  let origin: CGPoint
  let scale: CGFloat
  let ink: InkColor
  let light: GlowPalette
  let highContrast: Bool

  init?(field: TranscriptField) {
    guard let manager = field.textLayoutManager else {
      return nil
    }

    self.manager = manager
    light = field.theme.palette(for: field)

    #if os(macOS)
      viewport = field.visibleRect
      origin = field.textContainerOrigin
      scale = field.window?.backingScaleFactor ?? 2
      ink = .textColor
      highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
    #else
      viewport = field.bounds
      let inset = field.textContainerInset
      origin = CGPoint(x: inset.left, y: inset.top)
      scale = field.traitCollection.displayScale
      ink = .label
      highContrast = field.traitCollection.accessibilityContrast == .high
    #endif

    guard viewport.width > 1, viewport.height > 1, scale > 0 else {
      return nil
    }
  }

  struct Palette {
    let ink: CGColor
    let provisional: CGColor
    let light: GlowPalette

    var tint: CGColor { light.ink(light.tones.violet) }
    var lead: CGColor { light.ink(light.tones.lead) }
    var wake: CGColor { light.ink(light.tones.wake) }
  }

  func palette() -> Palette {
    Palette(
      ink: ink.cgColor,
      provisional: ink.withAlphaComponent(highContrast ? 0.80 : 0.58).cgColor,
      light: light
    )
  }

  func bitmap() -> InkBitmap? {
    let visible = viewport.offsetBy(dx: -origin.x, dy: -origin.y)
    manager.ensureLayout(for: visible)

    return InkBitmap.render(viewport, scale: scale) { context in
      _ = manager.enumerateTextLayoutFragments(from: manager.documentRange.location) { fragment in
        let frame = fragment.layoutFragmentFrame
        if frame.intersects(visible) {
          let point = CGPoint(x: origin.x + frame.minX, y: origin.y + frame.minY)
          fragment.draw(at: point, in: context)
        }

        return frame.minY <= visible.maxY
      }
    }
  }

  func bitmap(of placeholder: String, font: InkFont) -> InkBitmap? {
    let size = CGSize(width: viewport.width - 2 * origin.x, height: viewport.height)
    let place = CGRect(origin: origin, size: size)

    return InkBitmap.render(viewport, scale: scale) { context in
      #if os(macOS)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        defer { NSGraphicsContext.restoreGraphicsState() }
        let color = InkColor.placeholderTextColor
      #else
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        let color = InkColor.secondaryLabel
      #endif

      (placeholder as NSString).draw(
        in: place,
        withAttributes: [.font: font, .foregroundColor: color]
      )
    }
  }

  /// One word from its own line. Tall glyphs of the next line would show in its box too soon.
  func word(in rect: CGRect) -> InkBitmap? {
    let box = rect.integral
    let middle = rect.midY - origin.y

    // Empty room around the glyphs, so a blurred word spreads instead of ending at its box.
    return InkBitmap.render(box.insetBy(dx: -6, dy: -6), scale: scale) { context in
      context.clip(to: box)
      _ = manager.enumerateTextLayoutFragments(from: manager.documentRange.location) { fragment in
        let frame = fragment.layoutFragmentFrame
        guard frame.maxY > middle else {
          return true
        }

        for line in fragment.textLineFragments {
          let bounds = line.typographicBounds.offsetBy(dx: frame.minX, dy: frame.minY)
          if bounds.minY <= middle && middle < bounds.maxY {
            line.draw(
              at: CGPoint(x: origin.x + bounds.minX, y: origin.y + bounds.minY),
              in: context
            )
          }
        }

        return false
      }
    }
  }

  func textRange(_ range: NSRange) -> NSTextRange? {
    guard let content = manager.textContentManager,
      let start = content.location(content.documentRange.location, offsetBy: range.location),
      let end = content.location(start, offsetBy: range.length)
    else {
      return nil
    }

    return NSTextRange(location: start, end: end)
  }

  func rectangles(for range: NSTextRange) -> [CGRect] {
    var rects: [CGRect] = []

    manager.enumerateTextSegments(in: range, type: .standard) { _, rect, _, _ in
      var frame = rect.offsetBy(dx: origin.x, dy: origin.y)
      // Descenders can reach just below the segment that TextKit reports.
      frame.size.height += 1
      if frame.intersects(viewport), !rects.contains(frame) {
        rects.append(frame)
      }

      return rect.minY + origin.y <= viewport.maxY
    }

    return rects
  }

  /// Places of emoji, which light must not paint over.
  func colorGlyphs(in text: String) -> [CGRect] {
    guard text.hasColorGlyphs else {
      return []
    }

    let emoji = text.indices.filter { String(text[$0]).hasColorGlyphs }
    return emoji.flatMap { index in
      let range = NSRange(index...index, in: text)
      return textRange(range).map(rectangles) ?? []
    }
  }

  func caret() -> CGRect? {
    let end = NSTextRange(location: manager.documentRange.endLocation)
    var caret: CGRect?

    manager.enumerateTextSegments(in: end, type: .selection) { _, rect, _, _ in
      caret = CGRect(
        x: origin.x + rect.minX + 1,
        y: origin.y + rect.minY,
        width: 2,
        height: rect.height
      )
      return false
    }

    return caret
  }
}

// MARK: - Field contract

extension TranscriptField {
  var processingSince: CFTimeInterval? {
    get { motion.processingSince }
    set { motion.processingSince = newValue }
  }

  var isListening: Bool {
    get { motion.listening }
    set { motion.listening = newValue }
  }

  func whenTranscriptVisible(_ completion: @escaping () -> Void) {
    motion.whenVisible(completion)
  }

  func sweepAfterPause() {
    motion.pauseSweep()
  }

  func revealAfterRise() {
    motion.delayEntrance()
  }

  func cancelReveal() {
    motion.cancel()
  }
}
