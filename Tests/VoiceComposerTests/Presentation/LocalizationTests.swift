import Foundation
import Testing

@testable import VoiceComposer

struct LocalizationTests {
  /// A label forgotten in one language would show its raw key there, such as "sendText".
  @Test func everyLanguageHasAllLabelsAndOneDownloadPlaceholder() throws {
    // given
    let english = Set(try table(in: "en").keys)
    #expect(!english.isEmpty)

    for language in Bundle.module.localizations {
      // when
      let labels = try table(in: language)
      let format = labels["downloadingProgress"]

      // then
      #expect(Set(labels.keys) == english, "Language: \(language)")
      #expect(format?.components(separatedBy: "%@").count == 2, "Language: \(language)")
    }
  }

  private func table(in language: String) throws -> [String: String] {
    let url = try #require(
      Bundle.module.url(
        forResource: "Localizable",
        withExtension: "strings",
        subdirectory: nil,
        localization: language
      )
    )
    return try #require(NSDictionary(contentsOf: url) as? [String: String])
  }
}
