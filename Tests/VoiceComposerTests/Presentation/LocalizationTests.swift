import Foundation
import Testing

@testable import VoiceComposer

struct LocalizationTests {
  /// A label forgotten in one language would show its raw key there, such as "sendText".
  @Test func everyLanguageTranslatesEveryLabel() throws {
    // given
    let english = try keys(in: "en")

    // when
    let incomplete = try Bundle.module.localizations.filter { language in
      try keys(in: language) != english
    }

    // then
    #expect(!english.isEmpty)
    #expect(incomplete.isEmpty)
  }

  private func keys(in language: String) throws -> Set<String> {
    let url = try #require(
      Bundle.module.url(
        forResource: "Localizable",
        withExtension: "strings",
        subdirectory: nil,
        localization: language
      )
    )
    let table = try #require(NSDictionary(contentsOf: url) as? [String: String])
    return Set(table.keys)
  }
}
