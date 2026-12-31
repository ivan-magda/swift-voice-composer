import Foundation

extension Proofreader {
  /// The checks a suggestion must pass before the editor receives it.
  public enum Validation: Sendable {
    /// Accept any nonblank reply. Use this for services that correct spelling or rewrite text.
    case nonBlank

    /// Check digits, signs and word order. Keep digit groups separated across dashes.
    /// Allow removal of hesitations and repeated words.
    ///
    /// This heuristic can miss changes in meaning, including a missing repetition or a change
    /// to punctuation. Review the result before sending it.
    case preserveWords

    /// A hesitation in one language can be an ordinary word in another, such as German "um".
    static func hesitations(for locale: Locale?) -> [String] {
      switch locale?.language.languageCode?.identifier {
      case "en":
        ["um", "uh", "ah"]
      case "de":
        ["äh", "ähm", "ah"]
      case "fr":
        ["euh", "ah"]
      default:
        []
      }
    }

    func verified(_ result: String, against text: String, locale: Locale?) throws -> String {
      guard !result.allSatisfy(\.isWhitespace) else {
        throw ProofreadingError.invalidResult
      }

      if self == .preserveWords, !preservesWords(result, of: text, locale: locale) {
        throw ProofreadingError.invalidResult
      }

      return result
    }
  }
}

// MARK: - Words

extension Proofreader.Validation {
  private func preservesWords(_ result: String, of text: String, locale: Locale?) -> Bool {
    guard preservesNumbers(result, of: text) else {
      return false
    }

    let original = words(in: text, locale: locale)
    let edited = words(in: result, locale: locale)
    let missing = Set(original).subtracting(edited)
    guard missing.isSubset(of: Self.hesitations(for: locale)) else {
      return false
    }

    // Each word must appear after the previous match. Avoid building a full edit script.
    var remaining = original[...]
    for word in edited {
      guard let match = remaining.firstIndex(of: word) else {
        return false
      }
      remaining = remaining.suffix(from: remaining.index(after: match))
    }

    return true
  }

  private func words(in text: String, locale: Locale?) -> [String] {
    let lowercase = locale.map { text.lowercased(with: $0) } ?? text.lowercased()
    let plain = lowercase.filter { $0 != "'" && $0 != "’" }
    var words: [String] = []

    plain.enumerateSubstrings(in: plain.startIndex..., options: .byWords) { word, _, _, _ in
      // Keep the letters in "3pm" and "A12". The digit check alone can't distinguish 3am.
      if let letters = word?.filter(\.isLetter), !letters.isEmpty {
        words.append(letters)
      }
    }

    return words
  }
}

// MARK: - Numbers

extension Proofreader.Validation {
  private enum DigitPrefix {
    case joined
    case separated
    case dash

    case minus
    case plus

    // Spaces can become hyphens in a phone number and commas can group thousands.
    // A dash between numbers must never disappear into a single run of digits.
    func matches(_ other: Self) -> Bool {
      switch (self, other) {
      case (.dash, .minus), (.minus, .dash),
        (.dash, .separated), (.separated, .dash),
        (.joined, .separated), (.separated, .joined):
        true
      default:
        self == other
      }
    }
  }

  private func preservesNumbers(_ result: String, of text: String) -> Bool {
    let original = digits(in: text)
    let edited = digits(in: result)

    return original.elementsEqual(edited) { before, after in
      before.digit == after.digit && before.prefix.matches(after.prefix)
    }
  }

  private func digits(in text: String) -> [(digit: Character, prefix: DigitPrefix)] {
    var digits: [(Character, DigitPrefix)] = []
    var start = text.startIndex

    for index in text.indices where text[index].isNumber {
      let gap = text[start..<index]
      let prefix = digitPrefix(in: gap, followsDigit: !digits.isEmpty)
      digits.append((text[index], prefix))
      start = text.index(after: index)
    }

    return digits
  }

  private func digitPrefix(in gap: Substring, followsDigit: Bool) -> DigitPrefix {
    guard let last = gap.last else {
      return followsDigit ? .joined : .separated
    }

    // A dash between digits can represent subtraction or a separator, as in 555-1234.
    if followsDigit, gap == "-" || gap == "–" {
      return .dash
    }

    // A hyphen can join a Latin identifier such as Café-12. Preserve the minus
    // in unspaced text like 温度-5 and the explicit mathematical sign in x−5.
    if last == "-", let previous = gap.dropLast().last,
      previous.isLetter && String(previous).wholeMatch(of: /\p{script=Latin}/) != nil
    {
      return .separated
    }

    // Also recognize a spaced operator such as the minus in "5 − 3".
    let marker: String
    if followsDigit, last.isWhitespace {
      marker = gap.filter { !$0.isWhitespace }
    } else {
      marker = String(last)
    }

    switch marker {
    case "-", "−":
      return .minus
    case "+":
      return .plus
    default:
      return .separated
    }
  }
}
