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
    var samples = Samples()
    let tagger = NLTagger(tagSchemes: [.script])

    // A language switch can happen at a comma. Keep URLs, versions and decimals together.
    let clauses = text.split(separator: /[.!?,;:](?=\s)|[。！？\r\n]/)
    for (index, clause) in clauses.enumerated() {
      guard !Task.isCancelled else {
        return nil
      }

      let groups = groups(in: String(clause), tagger: tagger)
      for (script, words) in groups {
        if groups.count > 1, words.count == 1 || isName(words, script: script) {
          continue
        }

        samples.add(words, script: script, index: index)
      }
    }

    var locales: [Locale] = []
    for language in samples.languages {
      guard let language else {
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
  private struct Samples {
    private let recognizer = NLLanguageRecognizer()
    private var phrases: [(index: Int, language: NLLanguage?)] = []
    private var knownScripts: Set<NLTag?> = []
    private var fragments: [NLTag?: (index: Int, words: [String])] = [:]

    mutating func add(_ words: [Substring], script: NLTag?, index: Int) {
      // Short phrases such as “In general” can look like another language out of context.
      // Keep confident switches like “Vielen Dank” and pool weaker clues by script.
      let short = words.count < 4
      let language = words.count > 1 ? identify(words, threshold: short ? 0.8 : 0.5) : nil
      if short && language == nil {
        fragments[script, default: (index, [])].words.append(contentsOf: words.map(String.init))
        return
      }

      knownScripts.insert(script)
      phrases.append((index, language))
    }

    var languages: [NLLanguage?] {
      var samples = phrases
      for (script, fragment) in fragments where !knownScripts.contains(script) {
        if fragment.words.count > 1 {
          let language = identify(fragment.words, threshold: 0.5)
          samples.append((fragment.index, language))
        }
      }

      return samples.sorted { $0.index < $1.index }.map(\.language)
    }

    private func identify(_ words: [some StringProtocol], threshold: Double) -> NLLanguage? {
      recognizer.reset()
      recognizer.processString(words.joined(separator: " "))
      let scores = recognizer.languageHypotheses(withMaximum: 2)
      return scores.first { $0.value > threshold }?.key
    }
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

  private static func isName(_ words: [Substring], script: NLTag?) -> Bool {
    // Allow names and short Latin product terms such as “iOS SDK” and “REST API”.
    let latin = script?.rawValue == "Latn"
    guard words.count <= 4 else {
      return false
    }

    return words.allSatisfy { word in
      word.contains(where: \.isUppercase)
        && (word.contains(where: \.isLowercase) || (latin && word.count <= 4))
    }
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
