import Foundation
import NaturalLanguage

package struct ProofreadingLanguage: Equatable, Sendable {
  /// Distinct locales in order of appearance, starting with the first identifiable phrase.
  package let locales: [Locale]

  func availability(using check: (Locale) -> Proofreader.Availability) -> Proofreader.Availability {
    for locale in locales {
      let availability = check(locale)
      if availability != .available {
        return availability
      }
    }

    return .available
  }

  package static func resolve(_ text: String, preferred: Locale) -> Self? {
    let recognizer = NLLanguageRecognizer()
    var locales: [Locale] = []

    for phrase in phrases(in: text) {
      guard !Task.isCancelled, let language = identify(phrase, with: recognizer) else {
        return nil
      }

      let locale = locale(for: language, preferred: preferred)
      if !locales.contains(locale) {
        locales.append(locale)
      }
    }

    return locales.isEmpty ? nil : Self(locales: locales)
  }
}

// MARK: - Language evidence

extension ProofreadingLanguage {
  private static func phrases(in text: String) -> [String] {
    let tagger = NLTagger(tagSchemes: [.script])

    // A language switch can happen at a comma. Keep URLs, versions and decimals together.
    let clauses = text.split(separator: /[.!?,;:](?=\s)|[。！？\r\n]/)
    var knownScripts: Set<NLTag?> = []
    var fragments: [NLTag?: (index: Int, words: [String])] = [:]
    var phrases: [(index: Int, text: String)] = []

    for (index, clause) in clauses.enumerated() {
      guard !Task.isCancelled else {
        return []
      }

      let groups = groups(in: String(clause), tagger: tagger)
      for (script, words) in groups {
        if words.count == 1, groups.count == 1 {
          fragments[script, default: (index, [])].words.append(String(words[0]))
        } else if words.count > 1, !isName(words) {
          knownScripts.insert(script)
          phrases.append((index, words.joined(separator: " ")))
        }
      }
    }

    // Short answers separated by punctuation can reveal a second script together.
    // Prefer a longer sample when we already have one for that script.
    for (script, fragment) in fragments where !knownScripts.contains(script) {
      if fragment.words.count > 1 {
        phrases.append((fragment.index, fragment.words.joined(separator: " ")))
      }
    }

    return phrases.sorted { $0.index < $1.index }.map(\.text)
  }

  // Group by script even without punctuation. A product name in another script can
  // interrupt a sentence without changing the language of the surrounding words.
  private static func groups(in clause: String, tagger: NLTagger) -> [(NLTag?, [Substring])] {
    tagger.string = clause
    let tokens = tagger.tags(
      in: clause.startIndex..<clause.endIndex,
      unit: .word,
      scheme: .script,
      options: [.omitWhitespace, .omitPunctuation, .omitOther, .joinContractions]
    )

    var scripts: [NLTag?: [Substring]] = [:]
    for (script, range) in tokens where clause[range].contains(where: \.isLetter) {
      scripts[script, default: []].append(clause[range])
    }

    return scripts.sorted { $0.value[0].startIndex < $1.value[0].startIndex }
  }

  private static func isName(_ words: [Substring]) -> Bool {
    words.count <= 3
      && words.allSatisfy { word in
        word.contains(where: \.isUppercase) && word.contains(where: \.isLowercase)
      }
  }

  private static func identify(
    _ phrase: String,
    with recognizer: NLLanguageRecognizer
  ) -> NLLanguage? {
    recognizer.reset()
    recognizer.processString(phrase)

    // Require a majority even if the runner-up would also be supported.
    let scores = recognizer.languageHypotheses(withMaximum: 2)
    return scores.first { $0.value > 0.5 }?.key
  }

  private static func locale(for language: NLLanguage, preferred: Locale) -> Locale {
    let detected = Locale(identifier: language.rawValue)

    guard detected.language.languageCode == preferred.language.languageCode,
      detected.language.script == preferred.language.script
    else {
      return detected
    }

    return preferred
  }
}
