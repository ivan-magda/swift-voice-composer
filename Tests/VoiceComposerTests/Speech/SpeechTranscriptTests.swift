import CoreMedia
import Testing

@testable import VoiceComposer

struct SpeechTranscriptTests {
  @Test
  func rangeReplacementPreservesAdjacentSpeechAndRetractsEmptyResults() {
    // given
    var transcript = SpeechTranscript()
    transcript.replace(interval(from: 0, to: 2), with: "Давай в семь")
    transcript.replace(interval(from: 2, to: 3), with: " у ме")
    transcript.replace(interval(from: 4, to: 5), with: " завтра")

    // when
    transcript.replace(interval(from: 2, to: 4), with: " у метро")
    transcript.replace(interval(from: 4, to: 5), with: "")

    // then
    #expect(transcript.text == "Давай в семь у метро")
  }

  @Test
  func legacySuffixAfterSilenceRetainsAnUnconfirmedPrefix() {
    // given
    var transcript = LegacyTranscript()
    transcript.update("Not at seven", range: 0.2..<1.2, hasMetadata: true, isFinal: false)

    // when
    transcript.update("at", range: 4.1..<4.5, hasMetadata: true, isFinal: false)
    transcript.update("at eight", range: 4.1..<5.8, hasMetadata: true, isFinal: true)

    // then
    #expect(transcript.text == "Not at seven at eight")
    #expect(!transcript.complete)
  }

  @Test
  func cumulativeLegacyFinalReplacesOverlappingPhrasesIncludingNewPunctuation() {
    // given
    var transcript = LegacyTranscript()
    transcript.update("Not at seven", range: 0.2..<1.2, hasMetadata: true, isFinal: false)
    transcript.update("at eight", range: 4.1..<5.8, hasMetadata: true, isFinal: false)

    // when
    transcript.update("Not at seven, at eight.", range: 0.2..<5.8, hasMetadata: true, isFinal: true)

    // then
    #expect(transcript.text == "Not at seven, at eight.")
    #expect(transcript.complete)
  }

  @Test
  func emptyLegacyFinalPreservesWordsForReview() {
    // given
    var transcript = LegacyTranscript()
    transcript.update("У метро", range: 0.2..<2, hasMetadata: true, isFinal: false)

    // when
    transcript.update("", range: nil, hasMetadata: true, isFinal: true)

    // then
    #expect(transcript.text == "У метро")
    #expect(!transcript.complete)
  }

  @Test
  func placeholderTimesDoNotDuplicateTheFirstWords() {
    // given
    var transcript = LegacyTranscript()
    transcript.update("Can you", range: 0..<0.022, hasMetadata: false, isFinal: false)

    // when
    transcript.update("Can you", range: 0.66..<1.2, hasMetadata: false, isFinal: true)

    // then
    #expect(transcript.text == "Can you")
    #expect(transcript.complete)
  }

  @Test(arguments: [("", true), ("At seven", false)])
  func anEmptyFinalResultIsConclusiveOnlyAfterSilence(heard: String, conclusive: Bool) {
    // given
    var transcript = LegacyTranscript()
    transcript.update(heard, range: nil, hasMetadata: false, isFinal: false)

    // when
    transcript.update("", range: nil, hasMetadata: false, isFinal: true)

    // then
    #expect(transcript.isConclusive == conclusive)
    #expect(transcript.text == heard)
  }

  @Test
  func unconfirmedSuffixCannotEraseTimedSpeechAfterSilence() {
    // given
    var transcript = LegacyTranscript()
    transcript.update("Not at seven", range: 0.2..<1.2, hasMetadata: true, isFinal: false)

    // when
    transcript.update("at", range: 0..<0.011, hasMetadata: false, isFinal: false)
    transcript.update("at eight", range: nil, hasMetadata: false, isFinal: false)
    let provisional = transcript.text
    transcript.update("at eight", range: 4.1..<5.8, hasMetadata: true, isFinal: true)

    // then
    #expect(provisional == "Not at seven at eight")
    #expect(transcript.text == "Not at seven at eight")
    #expect(!transcript.complete)
  }
}

// MARK: - Audio fixtures

extension SpeechTranscriptTests {
  private func interval(from start: Int64, to end: Int64) -> CMTimeRange {
    CMTimeRange(
      start: CMTime(value: start, timescale: 1),
      end: CMTime(value: end, timescale: 1)
    )
  }
}
