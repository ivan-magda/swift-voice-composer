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

  private func signedDigits(in text: String) -> String {
    var digits = ""
    for index in text.indices where text[index].isNumber {
      if let sign = sign(beforeNumberIn: text[..<index]) {
        digits.append(sign)
      }
      digits.append(text[index])
    }
    return digits
  }

  /// Keep the minus in "-5" but allow a hyphen in "COVID-19" or a phone number.
  private func sign(beforeNumberIn prefix: Substring) -> Character? {
    guard let sign = prefix.last, sign == "+" || sign == "-" || sign == "−" else {
      return nil
    }

    // A mathematical minus is unambiguous. Only treat a hyphen after a letter as
    // punctuation in ASCII identifiers. Text such as "温度-5" needs no space before a sign.
    if sign == "−" {
      return "-"
    }

    if let previous = prefix.dropLast().last {
      let identifierHyphen = sign == "-" && previous.isASCII && previous.isLetter
      if previous.isNumber || identifierHyphen {
        return nil
      }
    }

    return sign
  }

  private func words(in text: String, locale: Locale) -> [String] {
    let plain = text.lowercased(with: locale).filter { $0 != "'" && $0 != "’" }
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
