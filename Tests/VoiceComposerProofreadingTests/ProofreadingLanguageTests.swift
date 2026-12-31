import Foundation
import Testing

@testable import VoiceComposerProofreading

struct ProofreadingLanguageTests {
  @Test(arguments: [
    ("I will ask Иван Петров to review the pull request on GitHub.", "en-GB", "en-GB"),
    ("Я использую SwiftUI и GitHub для работы каждый день.", "en-US", "ru"),
    ("Ми зустрінемося завтра вранці біля нашого офісу.", "en-US", "uk"),
    ("明日はApple Watchの発表会に行きます。", "ja-JP", "ja-JP"),
  ])
  func theTextDeterminesTheLanguageAndThePreferenceCanSupplyARegion(
    text: String,
    preferred: String,
    expected: String
  ) {
    // given
    let preference = Locale(identifier: preferred)

    // when
    let result = ProofreadingLanguage.resolve(text, preferred: preference)

    // then
    #expect(result?.locales == [Locale(identifier: expected)])
  }

  @Test func aMixedDraftRequiresSupportForEveryLanguage() throws {
    // given
    let text = "Please send me the document. Wir treffen uns um zehn Uhr."
    let preferred = Locale(identifier: "en-US")
    let draft = try #require(ProofreadingLanguage.resolve(text, preferred: preferred))

    // when
    let englishOnly = draft.availability { $0 == preferred ? .available : .unsupportedLocale }
    let multilingual = draft.availability { _ in .available }

    // then
    #expect(englishOnly == .unsupportedLocale)
    #expect(multilingual == .available)
  }

  @Test(arguments: ["OK", "да", "123 🎙️", "SwiftUI"])
  func ambiguousDraftsDoNotFallBackToThePreferredLanguage(text: String) {
    // given
    let english = Locale(identifier: "en-US")

    // when
    let result = ProofreadingLanguage.resolve(text, preferred: english)

    // then
    #expect(result == nil)
  }

  @Test(arguments: [
    (
      "Я сейчас говорю по-русски and now I'm talking in English. Now I'm talking in English.",
      "ru", "en-US"
    ),
    ("I will send you the document after our meeting давай обсудим завтра", "en-US", "ru"),
    ("The meeting is scheduled for tomorrow at six. Так, хорошо, спасибо.", "en-US", "ru"),
    ("I will be there in the morning, mañana te llamo por teléfono.", "en-US", "es"),
    ("Wir treffen uns um 10 Uhr. Please remember to bring the form tomorrow.", "de", "en-US"),
  ])
  func languageSwitchesIncludeEveryLanguageOnceInReadingOrder(
    text: String,
    first: String,
    second: String
  ) {
    // given
    let english = Locale(identifier: "en-US")

    // when
    let result = ProofreadingLanguage.resolve(text, preferred: english)

    // then
    #expect(result?.locales == [Locale(identifier: first), Locale(identifier: second)])
  }
}
