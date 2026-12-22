import CoreGraphics
import Testing

@testable import VoiceComposer

struct LevelHistoryTests {
  /// Sparse readings must not leave silent gaps. Frequent ones must not make the strip race.
  @Test(arguments: [4, 10, 30, 125])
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
