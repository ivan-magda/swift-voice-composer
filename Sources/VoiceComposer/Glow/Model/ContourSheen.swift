import Foundation

/// The field, its edge and its characters share the same two fronts, measured in points.
enum ContourSheen {
  static let onceDuration: TimeInterval = 1.15

  struct Front {
    let center: CGFloat
    let slope: CGFloat
    let power: CGFloat
    let phase: CGFloat

    var vector: SIMD4<Float> {
      SIMD4(Float(center), Float(slope), Float(power), Float(phase))
    }
  }

  static func fronts(width: CGFloat, time: TimeInterval, once: Bool) -> (Front, Front) {
    let first = once ? time / onceDuration : time.truncatingRemainder(dividingBy: 2.6) / 1.6
    let second = once ? -1 : (time - 0.9).truncatingRemainder(dividingBy: 3.5) / 2.3

    return (
      Front(
        center: position(at: first, width: width),
        slope: 0.55,
        power: (0...1).contains(first) ? 1 : 0,
        phase: 0
      ),
      Front(
        center: position(at: second, width: width),
        slope: -0.3,
        power: (0...1).contains(second) ? 0.6 : 0,
        phase: 2
      )
    )
  }
}

// MARK: - Sweep

extension ContourSheen {
  private static func position(at fraction: Double, width: CGFloat) -> CGFloat {
    let progress = fraction * (0.55 + 0.45 * fraction * (3 - 2 * fraction))
    return progress * (width + 220) - 110
  }
}
