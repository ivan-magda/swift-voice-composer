import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
  typealias InkColor = NSColor
#else
  import UIKit
  typealias InkColor = UIColor
#endif

@MainActor
struct TextGeometry {
  let manager: NSTextLayoutManager
  let viewport: CGRect
  let origin: CGPoint
  let scale: CGFloat
  let ink: InkColor
  let accent: InkColor
  let dark: Bool
  let highContrast: Bool

  init?(_ field: TranscriptField) {
    guard let manager = field.textLayoutManager else {
      return nil
    }

    self.manager = manager
    #if os(macOS)
      viewport = field.visibleRect
      origin = field.textContainerOrigin
      scale = field.window?.backingScaleFactor ?? 2
      ink = .textColor
      accent = .controlAccentColor
      highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
      dark = field.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    #else
      viewport = field.bounds
      let inset = field.textContainerInset
      origin = CGPoint(x: inset.left, y: inset.top)
      scale = field.traitCollection.displayScale
      ink = .label
      accent = field.inkAccent
      highContrast = field.traitCollection.accessibilityContrast == .high
      dark = field.traitCollection.userInterfaceStyle == .dark
    #endif

    guard viewport.width > 1, viewport.height > 1, scale > 0 else {
      return nil
    }
  }

  struct Palette {
    let ink: CGColor
    let tint: CGColor
    let provisional: CGColor
    let lead: CGColor
    let wake: CGColor
  }

  func palette() -> Palette {
    let light = GlowPalette(accent: accent, dark: dark, highContrast: highContrast)
    return Palette(
      ink: ink.cgColor,
      tint: tint(light.violet),
      provisional: ink.withAlphaComponent(highContrast ? 0.80 : 0.58).cgColor,
      lead: tint(light.lead),
      wake: tint(light.wake)
    )
  }

  private func tint(_ light: SIMD4<Float>) -> CGColor {
    let channel: (Float) -> CGFloat = { value in
      let strength = CGFloat(value)
      if highContrast {
        return dark ? 0.55 + 0.45 * strength : 0.40 * strength
      }

      return dark ? 0.20 + 0.80 * strength : 0.74 * strength
    }
    return CGColor(
      red: channel(light.x),
      green: channel(light.y),
      blue: channel(light.z),
      alpha: 1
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
      let frame = rect.offsetBy(dx: origin.x, dy: origin.y)
      if frame.intersects(viewport), !rects.contains(frame) {
        rects.append(frame)
      }
      return rect.minY + origin.y <= viewport.maxY
    }
    return rects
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
