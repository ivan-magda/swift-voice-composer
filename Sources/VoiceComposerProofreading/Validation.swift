import Foundation

extension Proofreader {
  /// The checks a suggestion must pass before the editor receives it.
  public enum Validation: Sendable {
    /// Accept any nonblank reply. Use this for services that correct spelling or rewrite text.
    case nonBlank

    /// Check digit sequence and word order. Allow removal of hesitations and repeated words.
    ///
    /// This heuristic can miss changes in meaning, including a missing repetition or a change
    /// to punctuation. Review the result before sending it.
    case preserveWords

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
    guard result.filter(\.isNumber) == text.filter(\.isNumber) else {
      return false
    }

    let original = words(in: text)
    let edited = words(in: result)
    let missing = Set(original).subtracting(edited)
    guard missing.isSubset(of: hesitations(for: locale)) else {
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

  /// A hesitation in one language can be an ordinary word in another, such as German "um".
  private func hesitations(for locale: Locale) -> Set<String> {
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

  /// Numbers are checked separately so "7 30" can become "7:30".
  private func words(in text: String) -> [String] {
    let plain = text.lowercased().filter { $0 != "'" && $0 != "’" }
    var words: [String] = []

    plain.enumerateSubstrings(in: plain.startIndex..., options: .byWords) { word, _, _, _ in
      if let word, !word.contains(where: \.isNumber) {
        words.append(word)
      }
    }

    return words
  }
}
