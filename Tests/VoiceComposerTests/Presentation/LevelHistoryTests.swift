import CoreGraphics
import Testing

@testable import VoiceComposer

struct LevelHistoryTests {
  /// Counting readings instead of time would make the strip race on small hardware buffers.
  @Test(arguments: [10, 30, 125])
  func scrollSpeedIsIndependentOfTheMeterRate(_ rate: Int) {
    // given
    var history = LevelHistory(step: 0.1)

    // when
    for reading in 1...rate {
      history.append(0.5, at: Double(reading) / Double(rate))
    }

    // then
    #expect(history.peaks == Array(repeating: 0.5, count: 10))
  }
}
