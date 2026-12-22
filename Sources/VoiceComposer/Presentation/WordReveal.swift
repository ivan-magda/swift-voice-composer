import Foundation

/// Birth times are in the same clock as the field's glow. Ranges are TextKit UTF-16 offsets.
struct WordReveal {
  struct Arrival: Equatable {
    let range: NSRange
    let birth: TimeInterval
  }

  static let focus = 0.32
  static let cooling = 0.72
  static let dissolve = 0.28

  private(set) var arrivals: [Arrival] = []
  private(set) var provisionalRange: NSRange?
  var notBefore: TimeInterval = 0

  var readableAt: TimeInterval? {
    arrivals.map(\.birth).max().map { $0 + Self.focus }
  }

  var end: TimeInterval? {
    readableAt.map { $0 + Self.cooling }
  }

  mutating func transcribe(
    _ value: String,
    replacing previous: String,
    provisional: Bool,
    at now: TimeInterval
  ) {
    let prefix = value.commonPrefix(with: previous, options: .literal).utf16.count
    let words = Self.words(in: value)
    provisionalRange = provisional ? words.last : nil
    let added = words.drop { NSMaxRange($0) <= prefix }
    let stableEnd = added.first?.location ?? prefix

    arrivals.removeAll {
      NSMaxRange($0.range) > stableEnd || now >= $0.birth + Self.focus + Self.cooling
    }

    guard !added.isEmpty else {
      return
    }

    let interval = min(0.06, 0.75 / Double(added.count))
    let start = max(now, notBefore)
    for (index, range) in added.enumerated() {
      let birth = start + Double(index) * interval
      arrivals.append(Arrival(range: range, birth: birth))
    }
  }

  mutating func settle() {
    arrivals.removeAll()
  }

  mutating func rewrite(_ text: String, at time: TimeInterval) {
    let words = Self.words(in: text)
    // Bound even long rewrites. Their complete string is already in the text view.
    let interval = min(0.10, 1.6 / Double(max(1, words.count)))
    arrivals = words.enumerated().map { index, range in
      Arrival(range: range, birth: time + Double(index) * interval)
    }
    provisionalRange = nil
  }
}

// MARK: - Word boundaries

extension WordReveal {
  private static func words(in text: String) -> [NSRange] {
    text.split(whereSeparator: \.isWhitespace).map { word in
      NSRange(word.startIndex..<word.endIndex, in: text)
    }
  }
}
