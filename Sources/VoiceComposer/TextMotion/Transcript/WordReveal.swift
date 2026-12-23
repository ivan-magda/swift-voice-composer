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
    let words = Self.words(in: value)
    provisionalRange = provisional ? words.last : nil

    let births = Dictionary(uniqueKeysWithValues: arrivals.map { ($0.range, $0.birth) })

    let origins = Self.origins(of: words, in: value, among: previous)
    let added = origins.count { $0 == nil }
    let interval = min(0.06, 0.75 / Double(max(1, added)))
    var nextBirth = max(now, notBefore)

    arrivals = zip(words, origins).compactMap { range, origin in
      guard let origin else {
        defer { nextBirth += interval }
        return Arrival(range: range, birth: nextBirth)
      }

      guard let birth = births[origin], now < birth + Self.focus + Self.cooling else {
        return nil
      }

      return Arrival(range: range, birth: birth)
    }
  }

  mutating func settle() {
    arrivals.removeAll()
  }

  /// The whole text comes into focus at once, as when the original words return.
  mutating func refocus(_ text: String, at time: TimeInterval) {
    arrivals = Self.words(in: text).map { Arrival(range: $0, birth: time) }
    provisionalRange = nil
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

// MARK: - Word identity

extension WordReveal {
  private static func words(in text: String) -> [NSRange] {
    text.split(whereSeparator: \.isWhitespace).flatMap { run in
      let range = NSRange(run.startIndex..<run.endIndex, in: text)
      return run.unicodeScalars.contains(where: isWrittenWithoutSpaces)
        ? segments(of: range, in: text) : [range]
    }
  }

  /// Dictionary words. Punctuation belongs to the word before it.
  private static func segments(of run: NSRange, in text: String) -> [NSRange] {
    var starts: [Int] = []
    (text as NSString).enumerateSubstrings(
      in: run,
      options: [.byWords, .substringNotRequired]
    ) { _, word, _, _ in
      starts.append(word.location)
    }

    let edges = [run.location] + starts.dropFirst() + [NSMaxRange(run)]
    return zip(edges, edges.dropFirst()).map { NSRange(location: $0, length: $1 - $0) }
  }

  private static func isWrittenWithoutSpaces(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF:
      return true  // Thai, Lao, Burmese and Khmer.
    case 0x3040...0x30FF:
      return true  // Kana.
    default:
      return scalar.properties.isIdeographic
    }
  }

  /// The previous range of every word that was already on screen, or nil for a new word.
  private static func origins(
    of words: [NSRange],
    in value: String,
    among previous: String
  ) -> [NSRange?] {
    let old = Self.words(in: previous)
    let oldKeys = keys(old, in: previous)
    let newKeys = keys(words, in: value)

    // Recognizers mostly append. Diff only what lies between the matching ends.
    let head = zip(oldKeys, newKeys).prefix { $0 == $1 }.count
    let tail = zip(oldKeys.dropFirst(head).reversed(), newKeys.dropFirst(head).reversed())
      .prefix { $0 == $1 }.count

    let changed = newKeys[head..<(newKeys.count - tail)]
    let replaced = oldKeys[head..<(oldKeys.count - tail)]

    var origins = [NSRange?](repeating: nil, count: words.count)
    for index in 0..<head {
      origins[index] = old[index]
    }

    for index in 0..<tail {
      origins[words.count - 1 - index] = old[old.count - 1 - index]
    }

    var inserted: Set<Int> = []
    var removed: Set<Int> = []
    for change in changed.difference(from: replaced) {
      switch change {
      case .insert(let offset, _, _): inserted.insert(offset)
      case .remove(let offset, _, _): removed.insert(offset)
      }
    }

    let kept = changed.indices.filter { !inserted.contains($0 - head) }
    let survivors = replaced.indices.filter { !removed.contains($0 - head) }

    for (index, origin) in zip(kept, survivors) {
      origins[index] = old[origin]
    }

    return origins
  }

  /// Late capitals and punctuation settle in place. They do not make a new word.
  private static func keys(_ words: [NSRange], in text: String) -> [String] {
    let source = text as NSString
    return words.map { range in
      let word = source.substring(with: range).lowercased()
      let letters = word.trimmingCharacters(in: .punctuationCharacters)
      return letters.isEmpty ? word : letters
    }
  }
}
