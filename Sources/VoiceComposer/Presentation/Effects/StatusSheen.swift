import Foundation
import QuartzCore

/// A light over the status, while the panel can only wait and nothing else on it moves.
@MainActor
final class StatusSheen {
  private var start: TimeInterval?
  private var sheen: CALayer?

  /// Call after every layout. The light follows the clock, so drawing it anew doesn't show.
  func shine(over bitmap: InkBitmap?, in layer: CALayer, light: GlowPalette) {
    let start = start ?? CACurrentMediaTime()
    stop()

    guard let bitmap else {
      return
    }

    self.start = start

    let parent = CALayer()
    parent.frame = layer.bounds
    InkSheen.add(over: bitmap, light: light, in: parent, start: start, once: false)
    withoutActions {
      layer.addSublayer(parent)
    }
    sheen = parent
  }

  func stop() {
    withoutActions {
      sheen?.removeFromSuperlayer()
    }
    sheen = nil
    start = nil
  }
}

// MARK: - Layers

extension StatusSheen {
  private func withoutActions(_ change: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    change()
    CATransaction.commit()
  }
}
