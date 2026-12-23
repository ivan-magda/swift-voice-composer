import QuartzCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// Text that leaves the field while its replacement comes into focus.
@MainActor
struct InkDeparture {
  private let image: InkBitmap
  private let viewport: CGRect
  private let time: TimeInterval

  init?(of field: TranscriptField, revealing plan: WordReveal, at time: TimeInterval) {
    guard field.animatesInk, let geometry = TextGeometry(field: field) else {
      return nil
    }

    // Words that have not arrived yet were never seen and must not flash on their way out.
    let now = CACurrentMediaTime()
    let unseen =
      plan.arrivals
      .filter { $0.birth > now }
      .compactMap { geometry.textRange($0.range) }

    guard let bitmap = Self.capture(field, draw: { geometry.bitmap() }) else {
      return nil
    }

    image = bitmap.erasing(unseen.flatMap(geometry.rectangles))
    viewport = geometry.viewport
    self.time = time
  }

  /// The invitation to speak, which the first word takes the place of.
  init?(placeholderOf field: TranscriptField, at time: TimeInterval) {
    guard field.animatesInk, let font = field.font, let geometry = TextGeometry(field: field),
      let bitmap = Self.capture(field, draw: { geometry.bitmap(of: field.placeholder, font: font) })
    else {
      return nil
    }

    image = bitmap
    viewport = geometry.viewport
    self.time = time
  }

  /// The old words stay where the eye left them, even if the new text scrolls elsewhere.
  func draw(in parent: CALayer, over current: CGRect) {
    guard time + WordReveal.dissolve > CACurrentMediaTime() else {
      return
    }

    let place = image.moved(from: viewport.origin, to: current.origin)
    InkLayers.dissolve(place, in: parent, at: time)
  }
}

// MARK: - Appearance

extension InkDeparture {
  /// The panel can change outside a layout pass, where text would take a default appearance.
  private static func capture(
    _ field: TranscriptField,
    draw: () -> InkBitmap?
  ) -> InkBitmap? {
    var bitmap: InkBitmap?
    #if os(macOS)
      field.effectiveAppearance.performAsCurrentDrawingAppearance {
        bitmap = draw()
      }
    #else
      field.traitCollection.performAsCurrent {
        bitmap = draw()
      }
    #endif
    return bitmap
  }
}
