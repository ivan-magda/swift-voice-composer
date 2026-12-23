import CoreGraphics
import Foundation
import QuartzCore

/// A lightweight equivalent while Metal compiles or when a system has no suitable GPU.
@MainActor
final class GlowFallback {
  let surface = CALayer()
  private let edge = CAShapeLayer()
  private let lights = [CAGradientLayer(), CAGradientLayer(), CAGradientLayer()]
  private let inside = CALayer()
  private let ribbon = CAGradientLayer()
  private let wave = CAShapeLayer()

  init() {
    edge.fillColor = nil
    edge.lineWidth = 1.2
    edge.shadowOffset = .zero
    surface.addSublayer(edge)

    inside.masksToBounds = true
    inside.cornerCurve = .continuous
    surface.addSublayer(inside)

    for light in lights {
      light.type = .radial
      light.startPoint = CGPoint(x: 0.5, y: 0.5)
      light.endPoint = CGPoint(x: 1, y: 1)
      inside.addSublayer(light)
    }

    ribbon.startPoint = CGPoint(x: 0, y: 0.25)
    ribbon.endPoint = CGPoint(x: 1, y: 0.75)
    ribbon.locations = [0, 0.52, 0.72, 0.86, 1]
    inside.addSublayer(ribbon)
    wave.fillColor = nil
    inside.addSublayer(wave)
  }

  func draw(_ frame: GlowFrame) {
    let rect = frame.fieldRect
    let radius = CGFloat(frame.field.z)
    let volume = CGFloat(frame.dynamics.y)
    let accent = tone(frame.palette.base)
    surface.frame = CGRect(origin: .zero, size: frame.size)
    surface.opacity = frame.dynamics.z

    edge.path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    edge.strokeColor = accent.copy(alpha: 0.29 + 0.2 * volume)
    edge.shadowColor = accent
    edge.shadowOpacity = 0.85
    edge.shadowRadius = 4 + 7 * volume

    inside.frame = rect
    inside.cornerRadius = radius

    drawLights(frame)
    drawSweep(frame)
  }
}

// MARK: - Orbiting lights

extension GlowFallback {
  private func drawLights(_ frame: GlowFrame) {
    let rect = frame.fieldRect
    let radius = CGFloat(frame.field.z)
    let volume = CGFloat(frame.dynamics.y)
    let points = [frame.azure, frame.violet, frame.ice]
    let colors = [frame.palette.azure, frame.palette.violet, frame.palette.ice]

    for (index, source) in points.enumerated() {
      let layer = lights[index]
      let point = CGPoint(x: CGFloat(source.x), y: CGFloat(source.y))
      let reach = CGFloat(source.w)
      layer.bounds.size = CGSize(width: 2 * reach, height: 28 + 15 * volume)
      layer.position = CGPoint(x: point.x - rect.minX, y: point.y - rect.minY)
      layer.opacity = frame.effect.w > 0 ? 0 : min(0.32, source.z * 0.24)

      // The light lies along the outline, also where it turns a corner.
      let nearest = CGPoint(
        x: max(rect.minX + radius, min(rect.maxX - radius, point.x)),
        y: max(rect.minY + radius, min(rect.maxY - radius, point.y))
      )
      let angle = atan2(point.y - nearest.y, point.x - nearest.x) + .pi / 2
      layer.setAffineTransform(CGAffineTransform(rotationAngle: angle))
      layer.colors = [
        tone(frame.palette.ice), tone(colors[index], opacity: 0.72),
        tone(colors[index], opacity: 0),
      ]
    }
  }
}

// MARK: - Transient light

extension GlowFallback {
  private func drawSweep(_ frame: GlowFrame) {
    let rect = inside.bounds
    let light = tone(frame.palette.base, opacity: 0)
    let lead = tone(frame.palette.lead)
    ribbon.colors = [
      light, tone(frame.palette.wake, opacity: 0.3), tone(frame.palette.base), lead, light,
    ]
    ribbon.bounds.size = CGSize(width: 136, height: rect.height)
    ribbon.position = CGPoint(x: CGFloat(frame.front.x) - 27, y: rect.midY)
    ribbon.opacity = frame.effect.w > 0 ? 0 : 0.28 * frame.front.z * frame.effect.z

    let progress = CGFloat(frame.effect.x)
    let radius = progress * (hypot(rect.width, rect.height) + 60)
    let circle = CGRect(x: rect.midX, y: rect.maxY, width: 0, height: 0)
      .insetBy(dx: -radius, dy: -radius)
    wave.path = CGPath(ellipseIn: circle, transform: nil)
    wave.strokeColor = lead
    wave.opacity = Float(0.22 * (1 - progress) * (1 - progress))
    wave.lineWidth = 12 + 28 * progress
  }

  private func tone(_ rgb: SIMD4<Float>, opacity: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(rgb.x), green: CGFloat(rgb.y), blue: CGFloat(rgb.z), alpha: opacity)
  }
}
