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
}
