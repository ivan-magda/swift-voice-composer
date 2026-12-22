import Foundation

#if os(macOS)
  import AppKit
  typealias GlowColor = NSColor
#else
  import UIKit
  typealias GlowColor = UIColor
#endif

/// Derives the rim, halo and refracted colors from the hosting app's accent.
struct GlowPalette {
  let base: SIMD4<Float>
  let azure: SIMD4<Float>
  let violet: SIMD4<Float>
  let ice: SIMD4<Float>
  let lead: SIMD4<Float>
  let wake: SIMD4<Float>

  init(accent: GlowColor, dark: Bool, highContrast: Bool) {
    let tint = Shade(accent)
    base = tint.rgb(0, dark ? 1 : 0)
    azure = tint.rgb(-0.025, highContrast ? 1 : 0, saturation: 0.9, value: 1.1)
    violet = tint.rgb(0.034)
    ice = tint.rgb(-0.012, saturation: 0.5, value: 1.15)
    lead = tint.rgb(-0.09, saturation: dark ? 0.7 : 0.8, value: 1.12)
    wake = tint.rgb(0.105, saturation: dark ? 0.8 : 0.9, value: 1.08)
  }
}

// MARK: - Colors

extension GlowPalette {
  private struct Shade {
    let hue: CGFloat
    let saturation: CGFloat
    let brightness: CGFloat

    init(_ color: GlowColor) {
      var hue: CGFloat = 0
      var saturation: CGFloat = 0
      var brightness: CGFloat = 0
      #if os(macOS)
        color.usingColorSpace(.sRGB)?.getHue(
          &hue,
          saturation: &saturation,
          brightness: &brightness,
          alpha: nil
        )
      #else
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: nil)
      #endif
      let muted = saturation < 0.25 || brightness < 0.3
      self.hue = muted ? 0.595 : hue
      self.saturation = muted ? 0.78 : saturation
      self.brightness = muted ? 1 : max(0.84, brightness)
    }

    func rgb(
      _ shift: CGFloat,
      _ flag: Float = 0,
      saturation: CGFloat = 1,
      value: CGFloat = 1
    ) -> SIMD4<Float> {
      let angle = hue + shift
      let color = GlowColor(
        hue: angle - floor(angle),
        saturation: min(1, self.saturation * saturation),
        brightness: min(1, brightness * value),
        alpha: 1
      )
      var red: CGFloat = 0
      var green: CGFloat = 0
      var blue: CGFloat = 0
      color.getRed(&red, green: &green, blue: &blue, alpha: nil)
      return SIMD4(Float(red), Float(green), Float(blue), flag)
    }
  }
}
