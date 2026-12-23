import CoreGraphics
import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// A pair of independent, soft outlines. The inner control never scales with the microphone.
/// The peak in one cycle sets the speed of the following cycle.
@MainActor
final class RecordingWaves {
  private let clock = ComposerDisplayLink()
  private let outer = CAShapeLayer()
  private let inner = CAShapeLayer()
  private var envelope = RecordingEnvelope()
  private var wide = RadialWave(phase: 0.3)
  private var narrow = RadialWave(phase: 1.6)
  private var lastTick: TimeInterval?

  func update(
    around button: MotionView,
    in surface: MotionView,
    level: Float,
    active: Bool
  ) {
    guard surface.window != nil, !surface.isHidden, !button.isHidden, !reduced else {
      stop()
      return
    }

    guard active || clock.isRunning else {
      return
    }

    if outer.superlayer == nil {
      insertOutlines(in: surface)
    }

    envelope.update(level: CGFloat(level), active: active)
    clock.start(in: surface) { [weak self, weak button, weak surface] now in
      guard let self else {
        return
      }

      guard let button, let surface, canDraw(around: button, in: surface) else {
        stop()
        return
      }

      advance(to: now, button: button)
    }
  }

  func stop() {
    clock.stop()
    lastTick = nil
    envelope = RecordingEnvelope()
    outer.removeFromSuperlayer()
    inner.removeFromSuperlayer()
  }
}

// MARK: - Drawing

extension RecordingWaves {
  private var reduced: Bool {
    #if os(macOS)
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #else
      UIAccessibility.isReduceMotionEnabled
    #endif
  }

  private func insertOutlines(in surface: MotionView) {
    #if os(macOS)
      surface.layer?.insertSublayer(outer, at: 0)
      surface.layer?.insertSublayer(inner, above: outer)
    #else
      surface.layer.insertSublayer(outer, at: 1)
      surface.layer.insertSublayer(inner, above: outer)
    #endif
  }

  private func canDraw(around button: MotionView, in surface: MotionView) -> Bool {
    guard let window = surface.window, !reduced else {
      return false
    }
    #if os(macOS)
      return !button.isHiddenOrHasHiddenAncestor && window.occlusionState.contains(.visible)
    #else
      return !button.isHidden && !surface.isHidden && !window.isHidden
        && window.windowScene?.activationState != .background
    #endif
  }

  private func advance(to now: TimeInterval, button: MotionView) {
    let delta = min(0.05, max(0, now - (lastTick ?? now)))
    lastTick = now
    envelope.advance(by: delta)
    if envelope.finished {
      stop()
      return
    }

    let frame = button.frame
    let radius = min(frame.height, frame.width) / 2
    let origin = CGPoint(x: frame.midX, y: frame.midY)

    #if os(macOS)
      let color = NSColor.systemRed.cgColor
    #else
      let color = UIColor.systemRed.resolvedColor(with: button.traitCollection).cgColor
    #endif

    let diameterRatio = envelope.expansion

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    outer.fillColor = color.copy(alpha: 0.16 * envelope.strength)
    inner.fillColor = color.copy(alpha: 0.28 * envelope.strength)

    outer.path = wide.advance(
      by: delta,
      level: envelope.level,
      radius: radius * diameterRatio,
      at: origin
    )
    inner.path = narrow.advance(
      by: delta,
      level: envelope.level,
      radius: radius * sqrt(diameterRatio),
      at: origin
    )
    CATransaction.commit()
  }
}

/// The exponential response gives the same decay in seconds at 60 and 120 Hz.
struct RecordingEnvelope {
  private var target: CGFloat = 0
  private var active = false
  private(set) var strength: CGFloat = 0
  private(set) var level: CGFloat = 0

  var finished: Bool { !active && strength == 0 }

  var expansion: CGFloat {
    // The thumb-sized button sits beside another control. Keep the outer edge inside the bar.
    1 + (0.37 + level * 0.68) * strength
  }

  mutating func update(level: CGFloat, active: Bool) {
    target = min(1, max(0, (level - 0.07) * 1.23))
    self.active = active
  }

  mutating func advance(by seconds: TimeInterval) {
    let retention = pow(0.9, seconds * 60)
    level = target + (level - target) * retention
    strength = min(1, max(0, strength + seconds * (active ? 1 / 0.35 : -1 / 0.15)))
  }
}

// MARK: - Eight point contour

private struct RadialWave {
  var phase: CGFloat
  private var progress: CGFloat = 0
  private var peak: CGFloat = 0
  private var speed: CGFloat = 0.9

  init(phase: CGFloat) {
    self.phase = phase
  }

  mutating func advance(
    by delta: TimeInterval,
    level: CGFloat,
    radius: CGFloat,
    at center: CGPoint
  ) -> CGPath {
    peak = max(peak, level)
    progress += speed * delta
    if progress >= 1 {
      progress -= 1
      phase += 1
      speed = 0.9 + peak * 3.1
      peak = 0
    }

    let eased = progress * progress * (3 - 2 * progress)
    let points = (0..<8).map { index -> CGPoint in
      let angle = CGFloat(index) * .pi / 4 + (phase + eased) * 0.17
      let start = amplitude(ofPoint: index, at: phase)
      let end = amplitude(ofPoint: index, at: phase + 1)
      let size = radius * (start + (end - start) * eased)
      return CGPoint(x: center.x + cos(angle) * size, y: center.y + sin(angle) * size)
    }

    return outline(through: points)
  }
}

// MARK: - Outline

extension RadialWave {
  private func amplitude(ofPoint index: Int, at cycle: CGFloat) -> CGFloat {
    0.96 + 0.055 * sin(CGFloat(index) * 4.12 + cycle * 2.37)
      + 0.028 * cos(CGFloat(index) * 1.32 - cycle * 3.1)
  }

  private func outline(through points: [CGPoint]) -> CGPath {
    let result = CGMutablePath()
    result.move(to: points[0])
    for index in points.indices {
      let previous = points[(index + 7) % 8]
      let start = points[index]
      let end = points[(index + 1) % 8]
      let next = points[(index + 2) % 8]

      let first = CGPoint(
        x: start.x + (end.x - previous.x) * 0.186,
        y: start.y + (end.y - previous.y) * 0.186
      )
      let last = CGPoint(
        x: end.x - (next.x - start.x) * 0.186,
        y: end.y - (next.y - start.y) * 0.186
      )
      result.addCurve(to: end, control1: first, control2: last)
    }

    result.closeSubpath()
    return result
  }
}
