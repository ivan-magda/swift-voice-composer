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

  /// Without its placeholder a language would never show how far the download is.
  @Test func everyLanguageLeavesRoomForThePercent() throws {
    // when
    let incomplete = try Bundle.module.localizations.filter { language in
      let format = try table(in: language)["downloadingProgress"]
      return format?.components(separatedBy: "%@").count != 2
    }

    // then
    #expect(incomplete.isEmpty)
  }

  private func keys(in language: String) throws -> Set<String> {
    Set(try table(in: language).keys)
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
