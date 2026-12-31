import Foundation

extension Proofreader {
  /// The checks a suggestion must pass before the editor receives it.
  public enum Validation: Sendable {
    /// Accept any nonblank reply. Use this for services that correct spelling or rewrite text.
    case nonBlank

    /// Check digit sequence, attached signs and word order. Allow removal of hesitations
    /// and repeated words.
    ///
    /// This heuristic can miss changes in meaning, including a missing repetition or a change
    /// to punctuation. Review the result before sending it.
    case preserveWords

    /// A hesitation in one language can be an ordinary word in another, such as German "um".
    static func hesitations(for locale: Locale) -> [String] {
      switch locale.language.languageCode?.identifier {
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

    func verified(_ result: String, against text: String, locale: Locale) throws -> String {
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

// MARK: - Words and numbers

extension Proofreader.Validation {
  private func preservesWords(_ result: String, of text: String, locale: Locale) -> Bool {
    guard signedDigits(in: result) == signedDigits(in: text) else {
      return false
    }

    let original = words(in: text)
    let edited = words(in: result)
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

  /// Keep signs next to digits while allowing punctuation changes like "7 30" to "7:30".
  private func signedDigits(in text: String) -> String {
    var digits = ""
    var previous: Character?

    for character in text {
      if character.isNumber {
        if previous == "-" || previous == "−" {
          digits.append("-")
        } else if previous == "+" {
          digits.append("+")
        }
        digits.append(character)
      }
      previous = character
    }

    return digits
  }

  private func words(in text: String) -> [String] {
    let plain = text.lowercased().filter { $0 != "'" && $0 != "’" }
    var words: [String] = []

    plain.enumerateSubstrings(in: plain.startIndex..., options: .byWords) { word, _, _, _ in
      // Keep the letters in "3pm" and "A12". The digit check alone can't distinguish 3am.
      if let letters = word?.filter({ !$0.isNumber }), letters.contains(where: \.isLetter) {
        words.append(letters)
      }
    }

    return words
  }
}
