import CoreGraphics

/// The panel's own sizes. Everything that the host or the reader decides is measured:
/// text, titles, digits, accessories and the available width.
enum PanelMetrics {
  #if os(macOS)
    static let control: CGFloat = 36
    static let action: CGFloat = 38
    static let gap: CGFloat = 6
    static let cornerRadius: CGFloat = 16
    static let bottomInset: CGFloat = 9
    /// Around the row of buttons inside the card.
    static let actionInset: CGFloat = 4
    /// Between buttons that must not be mistaken for each other.
    static let separation: CGFloat = 10
    static let minimumTrackWidth: CGFloat = 44
    static let minimumFieldWidth: CGFloat = 120
  #else
    static let control: CGFloat = 46
    static let action: CGFloat = 46
    static let gap: CGFloat = 8
    static let cornerRadius: CGFloat = control / 2
    static let bottomInset: CGFloat = 8
    /// Around a button that stands inside the card or the player.
    static let actionInset: CGFloat = 4
    static let minimumSpokenColumn: CGFloat = 160
    static let minimumTrackWidth: CGFloat = 60
    static let minimumFieldWidth: CGFloat = 120
  #endif

  static let sideInset: CGFloat = 12
  static let maximumWidth: CGFloat = 680
  static let toolGap: CGFloat = 6
  static let accessoryGap: CGFloat = 6

  /// A button that stands inside the card or the player.
  static let innerControl = control - 2 * actionInset

  /// From one row of controls to the next.
  static let row = control + gap
  /// The host bar around a single row.
  static let bar = control + 2 * bottomInset

  /// An accessory is as wide as its content while the field stays usable.
  static func accessoryWidth(for content: CGFloat, in row: CGFloat, count: Int) -> CGFloat {
    let free = row - action - gap - minimumFieldWidth
    let limit = free / CGFloat(max(1, count)) - accessoryGap
    return max(control, min(content.rounded(.up), limit))
  }

  /// Splits controls into rows, in reading order. A control never leaves the panel.
  static func rows(of widths: [CGFloat], in available: CGFloat, gap: CGFloat) -> [Range<Int>] {
    var rows: [Range<Int>] = []
    var start = 0
    var used: CGFloat = 0
    for (index, width) in widths.enumerated() {
      if index > start && used + gap + width > available {
        rows.append(start..<index)
        start = index
        used = 0
      }

      used += (index > start ? gap : 0) + width
    }

    if start < widths.count {
      rows.append(start..<widths.count)
    }

    return rows
  }
}
