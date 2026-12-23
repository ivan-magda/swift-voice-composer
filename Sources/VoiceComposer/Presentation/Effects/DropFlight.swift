import CoreGraphics
import Foundation

/// A short swell, a rising arc, then independent expansion of the four edges.
/// Sampled in elapsed time so the trajectory is independent of the screen's refresh rate.
enum DropFlight {
  case card
  case enhancement

  struct Sample {
    let rect: CGRect
    /// How far the drop has begun to open into its target.
    var spread: CGFloat = 0
    /// How much of the target may already show through.
    var reveal: CGFloat = 0
  }

  var duration: TimeInterval {
    self == .card ? 0.72 : 0.56
  }

  func sample(
    after time: TimeInterval,
    source: CGRect,
    target: CGRect
  ) -> Sample {
    let card = self == .card
    let swell = card ? 0.10 : 0.08
    let origin = CGPoint(x: card ? source.midX : source.minX + 15, y: source.minY + 3)
    let growth = min(1, max(0, time / swell))

    if growth < 1 {
      return Sample(rect: swelling(at: origin, growth: growth))
    }

    let arc = card ? 0.19 : 0.16
    let progress = min(1, (time - swell) / arc)
    let launch = CGPoint(x: origin.x, y: origin.y - 10)
    let apex = CGPoint(
      x: card ? target.midX : target.minX + target.height / 2,
      y: target.midY - (card ? 10 : 5)
    )
    let center = position(from: launch, to: apex, progress: progress, duration: arc)
    let drop = flying(at: center, progress: progress)

    let elapsed = max(0, time - swell - arc)
    let total = duration - swell - arc
    let rect = expand(drop, toward: target, after: elapsed, duration: total)
    let spread = ease(min(1, elapsed / total / 0.3))
    let reveal = ease(max(0, min(1, (elapsed / total - 0.4) / 0.6)))
    return Sample(rect: rect, spread: spread, reveal: reveal)
  }
}

// MARK: - Shape

extension DropFlight {
  /// The drop gathers on the edge of its source.
  private func swelling(at origin: CGPoint, growth: CGFloat) -> CGRect {
    let card = self == .card
    let width = (card ? 12 : 6) + (card ? 14 : 18) * ease(growth)
    let height = 6 + (card ? 14 : 18) * ease(growth)
    return CGRect(
      x: origin.x - width / 2,
      y: origin.y - 10 * growth * growth - height / 2,
      width: width,
      height: height
    )
  }

  /// In flight it stretches along the way and narrows across it.
  private func flying(at center: CGPoint, progress: CGFloat) -> CGRect {
    let card = self == .card
    let stretch = 1 + 0.14 * sin(progress * .pi)
    let side = (card ? 26 : 24) + (card ? 4 : 6) * progress
    let width = side / stretch
    let height = (card ? 20 + 10 * progress : side) * stretch
    return CGRect(
      x: center.x - width / 2,
      y: center.y - height / 2,
      width: width,
      height: height
    )
  }
}

// MARK: - Ballistics

extension DropFlight {
  private func ease(_ value: CGFloat) -> CGFloat {
    value * value * (3 - 2 * value)
  }

  private func position(
    from start: CGPoint,
    to end: CGPoint,
    progress: CGFloat,
    duration: TimeInterval
  ) -> CGPoint {
    let blend = ease(progress)
    let speed: CGFloat = self == .card ? 470 : min(950, 420 + 4.2 * abs(end.y - start.y))
    let momentum = -speed * duration * progress * pow(1 - progress, 2)
    let side = self == .card ? blend : ease(max(0, (progress - 0.36) / 0.64))
    return CGPoint(
      x: start.x + (end.x - start.x) * side,
      y: start.y + (end.y - start.y) * blend + momentum
    )
  }

  private func expand(
    _ initial: CGRect,
    toward target: CGRect,
    after time: TimeInterval,
    duration: TimeInterval
  ) -> CGRect {
    func edge(from start: CGFloat, to end: CGFloat, response: CGFloat) -> CGFloat {
      let rate = 2 * CGFloat.pi / response
      func spring(at seconds: CGFloat) -> CGFloat {
        1 - (1 + rate * seconds) * exp(-rate * seconds)
      }

      return start + (end - start) * min(1, spring(at: time) / spring(at: duration))
    }

    let card = self == .card
    let left = edge(from: initial.minX, to: target.minX, response: card ? 0.38 : 0.30)
    let right = edge(from: initial.maxX, to: target.maxX, response: card ? 0.38 : 0.36)
    let top = edge(from: initial.minY, to: target.minY, response: card ? 0.36 : 0.28)
    let bottom = edge(from: initial.maxY, to: target.maxY, response: card ? 0.40 : 0.28)
    return CGRect(x: left, y: top, width: max(1, right - left), height: max(1, bottom - top))
  }
}
