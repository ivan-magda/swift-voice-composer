import CoreMedia
import Foundation

/// Results can replace a volatile phrase, retract it, or start another phrase without
/// reissuing the previous one as final. Keep the best text for each audio range.
struct SpeechTranscript {
  private struct Phrase {
    let range: CMTimeRange
    let text: String
  }

  private var phrases: [Phrase] = []

  var text: String {
    phrases.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
  }

  mutating func replace(_ range: CMTimeRange, with text: String) {
    phrases.removeAll { phrase in
      phrase.range.start == range.start
        || (phrase.range.start < range.end && range.start < phrase.range.end)
    }

    guard !text.isEmpty else {
      return
    }

    let position = phrases.firstIndex { $0.range.start > range.start } ?? phrases.endIndex
    phrases.insert(Phrase(range: range, text: text), at: position)
  }
}

/// On-device legacy recognition can drop the start of a phrase after silence.
/// Retain a disjoint prefix for manual review until one final result covers it.
struct LegacyTranscript {
  private var phrases: [(text: String, end: TimeInterval)] = []
  private(set) var text = ""
  private(set) var complete = false

  /// Silence leaves no text to doubt.
  var isConclusive: Bool {
    complete || text.isEmpty
  }

  mutating func update(
    _ words: String,
    range: Range<TimeInterval>?,
    hasMetadata: Bool,
    isFinal: Bool
  ) {
    guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      complete = false
      return
    }

    // Partial results can have placeholder timestamps even when their duration is nonzero.
    // A provisional suffix must not replace earlier speech with reliable timing.
    guard let range, hasMetadata || isFinal else {
      let prefix = phrases.map(\.text).joined(separator: " ")
      text = prefix.isEmpty || words.hasPrefix(prefix) ? words : prefix + " " + words
      complete = isFinal && prefix.isEmpty
      return
    }

    // A cumulative result can revise punctuation and words across multiple phrases.
    phrases.removeAll { $0.end >= range.lowerBound }
    phrases.append((words, range.upperBound))
    text = phrases.map(\.text).joined(separator: " ")
    complete = isFinal && phrases.count == 1
  }
}
