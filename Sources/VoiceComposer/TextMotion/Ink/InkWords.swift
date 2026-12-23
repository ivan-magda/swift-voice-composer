import Foundation
import QuartzCore

/// Animated copies of the words that are still arriving.
@MainActor
struct InkWords {
  let plan: WordReveal
  let text: String
  let geometry: TextGeometry

  /// Returns the places where the real text has to stay hidden.
  func paint(in parent: CALayer) -> [CGRect] {
    let now = CACurrentMediaTime()
    let text = text as NSString
    var covered: [CGRect] = []

    for arrival in plan.arrivals {
      guard arrival.birth + WordReveal.focus + WordReveal.cooling > now,
        let range = geometry.textRange(arrival.range)
      else {
        continue
      }

      let colored = text.substring(with: arrival.range).hasColorGlyphs
      for rect in geometry.rectangles(for: range).map(\.integral) {
        guard let word = geometry.word(in: rect) else {
          continue
        }

        covered.append(rect)

        if colored {
          InkLayers.picture(word, born: arrival.birth, in: parent)
        } else {
          paint(word, arrival: arrival, at: rect.midX, in: parent)
        }
      }
    }

    return covered
  }
}

// MARK: - Ink

extension InkWords {
  private func paint(
    _ word: InkBitmap,
    arrival: WordReveal.Arrival,
    at center: CGFloat,
    in parent: CALayer
  ) {
    let palette = geometry.palette()
    let ink = arrival.range == plan.provisionalRange ? palette.provisional : palette.ink
    let tint = palette.light.ink(across: center / max(1, geometry.viewport.width))
    InkLayers.word(word, born: arrival.birth, ink: ink, tint: tint, in: parent)
  }
}

extension String {
  /// Emoji carry their own colors, which a mask would flatten into a silhouette.
  var hasColorGlyphs: Bool {
    unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
  }
}
