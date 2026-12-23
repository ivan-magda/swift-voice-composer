import Foundation
import SwiftUI

#if os(macOS)
  import AppKit
  typealias GlowColor = NSColor
#else
  import UIKit
  typealias GlowColor = UIColor
#endif

/// The rim, halo and refracted colors. Plain vectors in the order the shader reads them.
struct GlowTones {
  let base: SIMD4<Float>
  let azure: SIMD4<Float>
  let violet: SIMD4<Float>
  let ice: SIMD4<Float>
  let lead: SIMD4<Float>
  let wake: SIMD4<Float>
}

/// Theme colors resolved for the view that shows them.
struct GlowPalette {
  /// The shader draws up to this many.
  private static let capacity = 8

  let main: CGColor
  let tones: GlowTones

  /// A closed ring. It is empty when every light is a shade of the main color.
  let ring: [SIMD4<Float>]

  private let dark: Bool
  private let highContrast: Bool

  init(accent: GlowColor, glow: [GlowColor] = [], dark: Bool, highContrast: Bool) {
    self.dark = dark
    self.highContrast = highContrast
    main = accent.cgColor
    ring = glow.prefix(Self.capacity).map(\.channels)

    let mode: Float = dark ? 1 : 0
    let contrast: Float = highContrast ? 1 : 0
    guard !ring.isEmpty else {
      let tint = Shade(accent)
      tones = GlowTones(
        base: tint.rgb(shift: 0, flag: mode),
        azure: tint.rgb(shift: -0.025, flag: contrast, saturation: 0.9, value: 1.1),
        violet: tint.rgb(shift: 0.034),
        ice: tint.rgb(shift: -0.012, saturation: 0.5, value: 1.15),
        lead: tint.rgb(shift: -0.09, saturation: dark ? 0.7 : 0.8, value: 1.12),
        wake: tint.rgb(shift: 0.105, saturation: dark ? 0.8 : 0.9, value: 1.08)
      )
      return
    }

    tones = GlowTones(
      base: Self.color(at: 0, in: ring, flag: mode),
      azure: Self.color(at: 0, in: ring, flag: contrast),
      violet: Self.color(at: 1 / 3, in: ring),
      ice: Self.color(at: 2 / 3, in: ring),
      lead: Self.color(at: 0.75, in: ring, flag: Float(ring.count)),
      wake: Self.color(at: 0.25, in: ring)
    )
  }
}

// MARK: - Ring

extension GlowPalette {
  private static func color(
    at turn: CGFloat,
    in ring: [SIMD4<Float>],
    flag: Float = 0
  ) -> SIMD4<Float> {
    let place = (turn - floor(turn)) * CGFloat(ring.count)
    let index = min(ring.count - 1, Int(place))
    let next = ring[(index + 1) % ring.count]

    var color = ring[index] + (next - ring[index]) * Float(place - CGFloat(index))
    color.w = flag
    return color
  }
}

// MARK: - Ink

extension GlowPalette {
  /// The same hue, strong enough to read as text on the current surface.
  func ink(_ light: SIMD4<Float>) -> CGColor {
    let channel: (Float) -> CGFloat = { value in
      let strength = CGFloat(value)
      if highContrast {
        return dark ? 0.55 + 0.45 * strength : 0.40 * strength
      }

      return dark ? 0.20 + 0.80 * strength : 0.74 * strength
    }

    return CGColor(
      red: channel(light.x),
      green: channel(light.y),
      blue: channel(light.z),
      alpha: 1
    )
  }

  /// Text shows most of the ring from its leading to its trailing edge.
  func ink(across fraction: CGFloat) -> CGColor {
    ink(ring.isEmpty ? tones.violet : Self.color(at: 0.8 * fraction, in: ring))
  }

  /// A closed circle of light for the edge of a waiting button.
  var rim: [CGColor] {
    let lights = ring.isEmpty ? [tones.lead, tones.ice, tones.wake, tones.ice] : ring
    return (lights + lights.prefix(1)).map { light in
      CGColor(red: CGFloat(light.x), green: CGFloat(light.y), blue: CGFloat(light.z), alpha: 1)
    }
  }

  /// Live bars, from the oldest to the newest.
  func bar(at fraction: CGFloat) -> CGColor {
    ring.isEmpty ? main : ink(across: fraction)
  }
}

// MARK: - Colors

extension GlowColor {
  var channels: SIMD4<Float> {
    var red: CGFloat = 0
    var green: CGFloat = 0
    var blue: CGFloat = 0
    #if os(macOS)
      usingColorSpace(.sRGB)?.getRed(&red, green: &green, blue: &blue, alpha: nil)
    #else
      getRed(&red, green: &green, blue: &blue, alpha: nil)
    #endif
    // Wide colors have channels outside this range.
    let channels = SIMD4(Float(red), Float(green), Float(blue), 0)
    return channels.clamped(lowerBound: .zero, upperBound: .one)
  }
}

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
      shift: CGFloat,
      flag: Float = 0,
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

      var result = color.channels
      result.w = flag
      return result
    }
  }
}

// MARK: - Theme

extension VoiceComposerTheme {
  /// Resolves dynamic colors for one view's appearance.
  @MainActor
  func palette(for view: MotionView) -> GlowPalette {
    #if os(macOS)
      var accent = NSColor.controlAccentColor
      var colors: [NSColor] = []
      view.effectiveAppearance.performAsCurrentDrawingAppearance {
        accent = mainColor.usingColorSpace(.sRGB) ?? .systemBlue
        colors = glow.map { NSColor($0).usingColorSpace(.sRGB) ?? accent }
      }

      return GlowPalette(
        accent: accent,
        glow: colors,
        dark: view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua,
        highContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
      )
    #else
      let traits = view.traitCollection
      let accent = mainColor ?? view.superview?.tintColor ?? view.tintColor
      return GlowPalette(
        accent: (accent ?? .systemBlue).resolvedColor(with: traits),
        glow: glow.map { UIColor($0).resolvedColor(with: traits) },
        dark: traits.userInterfaceStyle == .dark,
        highContrast: traits.accessibilityContrast == .high
      )
    #endif
  }

  #if os(macOS)
    var mainColor: NSColor {
      tint.map { NSColor($0) } ?? .controlAccentColor
    }
  #else
    /// `nil` inherits the host's tint.
    var mainColor: UIColor? {
      tint.map { UIColor($0) }
    }
  #endif
}
