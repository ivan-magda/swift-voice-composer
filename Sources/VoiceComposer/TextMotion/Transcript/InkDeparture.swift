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

  init?(_ field: TranscriptField, revealing plan: WordReveal, at time: TimeInterval) {
    guard field.animatesInk, let geometry = TextGeometry(field) else {
      return nil
    }

    // Words that have not arrived yet were never seen and must not flash on their way out.
    let now = CACurrentMediaTime()
    let unseen =
      plan.arrivals
      .filter { $0.birth > now }
      .compactMap { geometry.textRange($0.range) }

    // The panel can change outside a layout pass, where text would take a default appearance.
    var bitmap: InkBitmap?
    #if os(macOS)
      field.effectiveAppearance.performAsCurrentDrawingAppearance {
        bitmap = geometry.bitmap()
      }
    #else
      field.traitCollection.performAsCurrent {
        bitmap = geometry.bitmap()
      }
    #endif

    guard let bitmap else {
      return nil
    }

    image = bitmap.erasing(unseen.flatMap(geometry.rectangles))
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
