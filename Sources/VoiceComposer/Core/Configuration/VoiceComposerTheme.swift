import SwiftUI

/// The colors of the panel: its light, new words, waveform and main actions.
///
/// Use a built-in theme or your own colors. Recording stays red in every theme.
///
/// ```swift
/// configuration.theme = VoiceComposerTheme(
///   tint: .teal,
///   glow: [.mint, .cyan, .indigo]
/// )
/// ```
public struct VoiceComposerTheme: Sendable, Equatable {
  /// The color of the main button, the played part of the waveform and the caret.
  ///
  /// White symbols appear on this color, so choose one with enough contrast. `nil` uses the tint
  /// color of the surrounding view on iOS and the system accent color on macOS.
  public var tint: Color?

  /// The colors that flow around the card and through new words and the live waveform.
  ///
  /// The colors form a ring, so the last one blends into the first. Only the first eight are used.
  /// If the list is empty, the light uses shades of the main color.
  public var glow: [Color]

  /// Creates a theme.
  ///
  /// Without arguments, the theme is the same as ``accent``.
  ///
  /// - Parameters:
  ///   - tint: The main color. Defaults to `nil`, which follows the app.
  ///   - glow: Up to eight colors of the light. Defaults to an empty list, which uses shades of the
  ///     main color.
  public init(tint: Color? = nil, glow: [Color] = []) {
    self.tint = tint
    self.glow = glow
  }
}

// MARK: - Built-in themes

extension VoiceComposerTheme {
  /// The app's own accent color, with light in its shades.
  public static let accent = VoiceComposerTheme()

  /// Violet actions with light in blue, lilac, rose, coral and amber.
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

  /// Teal actions with light in mint, turquoise, blue and violet, like the northern lights.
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

  /// Magenta actions with light in amber, coral, pink and violet, like an evening sky.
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
