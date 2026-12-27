import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// A single glyph mask follows scrolling. The light inside it follows the glass's clock.
@MainActor
enum InkSheen {
  static func add(
    over text: String,
    geometry: TextGeometry,
    in parent: CALayer,
    start: TimeInterval,
    once: Bool
  ) {
    guard let bitmap = geometry.bitmap()?.erasing(geometry.colorGlyphs(in: text)) else {
      return
    }

    add(over: bitmap, light: geometry.light, in: parent, start: start, once: once)
  }

  static func add(
    over bitmap: InkBitmap,
    light: GlowPalette,
    in parent: CALayer,
    start: TimeInterval,
    once: Bool
  ) {
    let glyphs = CALayer()
    glyphs.frame = bitmap.frame
    parent.addSublayer(glyphs)

    let mask = CALayer()
    mask.frame = glyphs.bounds
    mask.contentsScale = bitmap.scale
    mask.contents = bitmap.image
    glyphs.mask = mask

    let tones = light.tones
    let colors = [tones.wake, tones.violet, tones.lead].map(light.ink)
    let time = glyphs.convertTime(start, from: nil)

    if once {
      sweep(in: glyphs, colors: colors, start: time, duration: ContourSheen.onceDuration)
    } else {
      sweep(in: glyphs, colors: colors, start: time, duration: 1.6, period: 2.6)
      sweep(in: glyphs, colors: colors, start: time + 0.9, duration: 2.3, period: 3.5, second: true)
    }
  }
}

// MARK: - Light fronts

extension InkSheen {
  private static func sweep(
    in glyphs: CALayer,
    colors: [CGColor],
    start: TimeInterval,
    duration: TimeInterval,
    period: TimeInterval? = nil,
    second: Bool = false
  ) {
    let light = beam(height: glyphs.bounds.height + 100, colors: colors, second: second)
    glyphs.addSublayer(light)

    let travel = travel(
      across: glyphs.bounds.width,
      duration: duration,
      period: period,
      second: second
    )
    travel.beginTime = start
    travel.fillMode = .backwards
    light.add(travel, forKey: "sheen")
  }

  private static func beam(height: CGFloat, colors: [CGColor], second: Bool) -> CALayer {
    let light = CAGradientLayer()
    light.frame = CGRect(x: -400, y: -50, width: 240, height: height)
    light.anchorPoint = CGPoint(x: 0.8, y: 0.5)
    light.startPoint = CGPoint(x: 0, y: 0.5)
    light.endPoint = CGPoint(x: 1, y: 0.5)

    let (wake, tint, lead) = (colors[0], colors[1], colors[2])
    light.colors = [
      wake.copy(alpha: 0) ?? wake,
      wake.copy(alpha: 0.22) ?? wake,
      tint.copy(alpha: 0.65) ?? tint,
      tint,
      lead.copy(alpha: 0.74) ?? lead,
      lead.copy(alpha: 0) ?? lead,
    ]
    light.locations = [0, 0.38, 0.67, 0.80, 0.84, 0.97]
    light.opacity = second ? 0.54 : 0.89
    light.setAffineTransform(CGAffineTransform(rotationAngle: atan(second ? -0.3 : 0.55)))
    return light
  }

  /// Follows the front of the glass. A repeated sweep rests past the edge until its next period.
  private static func travel(
    across width: CGFloat,
    duration: TimeInterval,
    period: TimeInterval?,
    second: Bool
  ) -> CAKeyframeAnimation {
    let total = period ?? duration
    var positions: [CGFloat] = []
    var times: [NSNumber] = []

    for step in 0...32 {
      let local = duration * Double(step) / 32
      let fronts = ContourSheen.fronts(
        width: width,
        time: (second ? 0.9 : 0) + local,
        once: period == nil
      )
      positions.append(second ? fronts.1.center : fronts.0.center)
      times.append(NSNumber(value: local / total))
    }

    let animation = CAKeyframeAnimation(keyPath: "position.x")
    if period != nil {
      positions += [width + 320, width + 320]
      times += [NSNumber(value: duration / total + 0.05), 1]
      animation.repeatCount = .infinity
    }

    animation.values = positions
    animation.keyTimes = times
    animation.duration = total
    return animation
  }
}
