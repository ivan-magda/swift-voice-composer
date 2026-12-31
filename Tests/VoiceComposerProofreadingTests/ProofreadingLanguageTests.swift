import Foundation
import Testing

@testable import VoiceComposerProofreading

struct ProofreadingLanguageTests {
  @Test(arguments: [
    ("No problem. I can do that for you tomorrow.", "en-US", "en-US"),
    ("In general, I agree with your plan.", "en-US", "en-US"),
    ("We need eggs, some bread, orange juice, and olive oil.", "en-US", "en-US"),
    ("Vielen Dank.", "en-US", "de"),
    ("iOS SDK と API を更新しました。", "ja-JP", "ja-JP"),
    ("我用 iOS SDK 和 REST API 写了一个应用。", "zh-CN", "zh-CN"),
    ("I will ask Иван Петров to review the pull request on GitHub.", "en-GB", "en-GB"),
    ("Please send the document to Иван Иванович Петров before tomorrow.", "en-US", "en-US"),
    ("Please call Олександр Сергійович Коваленко after the meeting.", "en-US", "en-US"),
    ("I had lunch with Мария Анна Сергеевна Петрова yesterday.", "en-US", "en-US"),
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
    ("君の手紙を受け取りました PLEASE CALL ME TOMORROW", "ja", "en-US"),
    ("君の手紙を受け取りました Vielen Dank", "ja", "de"),
    ("Пришли мне пожалуйста документ Thank You", "ru", "en-US"),
    ("Please call me tomorrow Я НЕ БУДУ ТАМ", "en-US", "ru"),
    ("Please send me the document Давай поговорим завтра", "en-US", "ru"),
    ("Please send me the document. Vielen Dank.", "en-US", "de"),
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
