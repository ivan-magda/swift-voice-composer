import Foundation

/// The panel and recorder must agree on whether a draft has room for another whole frame.
struct RecordingLimit {
  static let sampleRate = 24_000.0

  let frames: Int

  var duration: TimeInterval {
    Double(frames) / Self.sampleRate
  }

  init(seconds: TimeInterval) {
    let limit = min(seconds * Self.sampleRate, Double(UInt32.max)).rounded(.down)
    frames = Int(exactly: limit) ?? 0
  }
}
