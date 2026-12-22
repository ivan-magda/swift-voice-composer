import SwiftUI

/// The panel's color identity: its light, spoken words, waveform and main actions.
///
/// Recording stays red and surfaces stay native in every theme.
public struct VoiceComposerTheme: Sendable, Equatable {
  /// The color of the main actions, the player and the caret.
  ///
  /// Use a color that stays legible under white symbols. `nil` keeps the host's accent.
  public var tint: Color?

  /// Colors that flow around the card and through new words and the waveform.
  ///
  /// The last color meets the first. Up to eight are used. An empty list derives
  /// the light from the main color.
  public var glow: [Color]

  public init(tint: Color? = nil, glow: [Color] = []) {
    self.tint = tint
    self.glow = glow
  }
}

// MARK: - Built-in themes

extension VoiceComposerTheme {
  /// Follows the host app's accent color.
  public static let accent = VoiceComposerTheme()

  /// The spectrum of Siri with Apple Intelligence: sky, lilac, rose, coral and amber.
  public static let intelligence = VoiceComposerTheme(
    tint: Color(red: 0.45, green: 0.35, blue: 0.95),
    glow: [
      Color(red: 0.11, green: 0.68, blue: 1.00),
      Color(red: 0.30, green: 0.53, blue: 1.00),
      Color(red: 0.72, green: 0.55, blue: 0.98),
      Color(red: 1.00, green: 0.46, blue: 0.74),
      Color(red: 1.00, green: 0.34, blue: 0.44),
      Color(red: 1.00, green: 0.54, blue: 0.24),
      Color(red: 1.00, green: 0.68, blue: 0.22),
      Color(red: 0.93, green: 0.56, blue: 0.80),
    ]
  )

  /// Northern lights: mint, turquoise and violet.
  public static let aurora = VoiceComposerTheme(
    tint: Color(red: 0.02, green: 0.52, blue: 0.47),
    glow: [
      Color(red: 0.20, green: 0.95, blue: 0.64),
      Color(red: 0.08, green: 0.82, blue: 0.83),
      Color(red: 0.24, green: 0.56, blue: 1.00),
      Color(red: 0.55, green: 0.42, blue: 1.00),
      Color(red: 0.13, green: 0.76, blue: 0.90),
    ]
  )

  /// Evening sky: amber, coral, magenta and plum.
  public static let sunset = VoiceComposerTheme(
    tint: Color(red: 0.80, green: 0.22, blue: 0.47),
    glow: [
      Color(red: 1.00, green: 0.72, blue: 0.28),
      Color(red: 1.00, green: 0.48, blue: 0.30),
      Color(red: 1.00, green: 0.30, blue: 0.46),
      Color(red: 0.84, green: 0.32, blue: 0.78),
      Color(red: 0.55, green: 0.36, blue: 0.95),
      Color(red: 1.00, green: 0.42, blue: 0.52),
    ]
  )
}
