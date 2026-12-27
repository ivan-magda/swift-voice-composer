import Foundation
import QuartzCore

/// A light over the status, while the panel can only wait and nothing else on it moves.
@MainActor
final class StatusSheen {
  private struct Picture: Equatable {
    let text: String
    let frame: CGRect
  }

  private var start: TimeInterval?
  private var picture: Picture?
  private var sheen: CALayer?

  /// A new percent only replaces the mask of the words, and the light goes on.
  func shine(
    over text: String,
    in layer: CALayer,
    light: GlowPalette,
    draw: () -> InkBitmap?
  ) {
    let next = Picture(text: text, frame: layer.bounds)
    guard next != picture, let bitmap = draw() else {
      return
    }

    let start = start ?? CACurrentMediaTime()
    stop()
    self.start = start
    picture = next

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
    picture = nil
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
