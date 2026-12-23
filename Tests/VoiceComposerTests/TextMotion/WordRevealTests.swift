import Foundation
import Testing

@testable import VoiceComposer

struct WordRevealTests {
  @Test func correctingAProvisionalWordKeepsThePrefixClock() throws {
    // given
    var words = WordReveal()
    words.transcribe("At se", replacing: "", provisional: true, at: 0)

    // when
    words.transcribe("At seven.", replacing: "At se", provisional: false, at: 0.2)

    // then
    #expect(words.arrivals.first?.birth == 0)
    #expect(words.arrivals.last?.birth == 0.2)
    #expect(words.arrivals.last?.range == NSRange(location: 3, length: 6))
    #expect(words.provisionalRange == nil)
    let ready = try #require(words.readableAt)
    #expect(abs(ready - 0.52) < 0.001)
  }

  @Test func appendingAfterAnEmojiAndNewlineUsesNativeOffsets() {
    // given
    var words = WordReveal()
    let prefix = "🎙️\nПривет "

    // when
    words.transcribe(prefix + "мир", replacing: prefix, provisional: true, at: 2)

    // then
    #expect(words.arrivals.count == 1)
    #expect(words.provisionalRange == NSRange(location: 11, length: 3))
  }

  @Test func aBurstWaitsForTheCardAndNeverScalesWithTheWholeDocument() throws {
    // given
    var words = WordReveal()
    words.notBefore = 1.31
    let paragraph = String(repeating: "station ", count: 1000)

    // when
    words.transcribe(paragraph, replacing: "", provisional: true, at: 1)

    // then
    #expect(words.arrivals.first?.birth == 1.31)
    let ready = try #require(words.readableAt)
    #expect(ready < 2.38)
  }

  @Test func punctuatingTheFirstWordLeavesTheReadPhraseAlone() {
    // given
    var words = WordReveal()
    let spoken = "no not at seven at eight by the old station entrance"
    words.transcribe(spoken, replacing: "", provisional: true, at: 0)

    // when
    let final = "No, not at seven at eight by the old station entrance"
    words.transcribe(final, replacing: spoken, provisional: false, at: 5)

    // then
    #expect(words.arrivals.isEmpty)
  }

  @Test(arguments: [
    ("今日は天気が", "今日は天気がいいです。"),
    ("ฉันจะไป", "ฉันจะไปโรงเรียน"),
    ("Meet at 東京駅", "Meet at 東京駅の前"),
  ])
  func appendingWithoutSpacesLeavesTheReadPhraseAlone(_ spoken: String, _ longer: String) throws {
    // given
    var words = WordReveal()
    words.transcribe(spoken, replacing: "", provisional: true, at: 0)

    // when
    words.transcribe(longer, replacing: spoken, provisional: true, at: 5)

    // then
    let read = spoken.utf16.count
    #expect(words.arrivals.first?.range.location == read)
    #expect(words.arrivals.last.map { NSMaxRange($0.range) } == longer.utf16.count)
    let provisional = try #require(words.provisionalRange)
    #expect(provisional.location >= read)
  }

  @Test func correctingTheMiddleRevealsOnlyThatWordAndShiftsTheTail() {
    // given
    var words = WordReveal()
    words.transcribe("Meet buy station", replacing: "", provisional: true, at: 0)

    // when
    let corrected = "Meet near station"
    words.transcribe(corrected, replacing: "Meet buy station", provisional: true, at: 0.5)

    // then
    #expect(
      words.arrivals == [
        .init(range: NSRange(location: 0, length: 4), birth: 0),
        .init(range: NSRange(location: 5, length: 4), birth: 0.5),
        // The third word was born 60 ms apart twice and moved one character right.
        .init(range: NSRange(location: 10, length: 7), birth: 0.12),
      ]
    )
    #expect(words.provisionalRange == NSRange(location: 10, length: 7))
  }

  @Test(arguments: [
    ("🌉", true),
    ("❤️", true),
    ("hi👍", true),
    ("7", false),
    ("#1", false),
    ("é", false),
  ])
  func onlyEmojiKeepTheirOwnColors(_ word: String, _ colored: Bool) {
    // when
    let keepsColors = word.hasColorGlyphs

    // then
    #expect(keepsColors == colored)
  }
}
