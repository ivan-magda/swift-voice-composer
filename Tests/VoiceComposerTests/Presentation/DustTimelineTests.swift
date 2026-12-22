import Testing

@testable import VoiceComposer

struct DustTimelineTests {
  @Test(arguments: [60, 120])
  func sweepDurationIsIndependentOfDisplayRate(_ rate: Int) {
    // given
    var timeline = DustTimeline()
    _ = timeline.advance(to: 0)

    // when
    for frame in 1...(rate / 2) {
      _ = timeline.advance(to: Double(frame) / Double(rate))
    }

    // then
    #expect(abs(timeline.position - 0.5) < 0.0001)
    let reachedEnd = timeline.advance(to: 0.62)
    #expect(reachedEnd)
    #expect(timeline.position == 0.61)
  }

  @Test
  func aSecondEditReversesThePartlyReassembledPlayer() {
    // given
    var timeline = DustTimeline()
    _ = timeline.advance(to: 0)
    _ = timeline.advance(to: 0.30)
    timeline.returning = true
    _ = timeline.advance(to: 0.41)

    // when
    timeline.returning = false
    let reachedEnd = timeline.advance(to: 0.46)

    // then
    #expect(!reachedEnd)
    #expect(abs(timeline.position - 0.196) < 0.0001)
  }

  @Test
  func firstKeyboardPresentationDoesNotUseUpTheSweep() {
    // given
    var timeline = DustTimeline()

    // when
    _ = timeline.advance(to: 0.32)
    _ = timeline.advance(to: 0.34)

    // then
    #expect(abs(timeline.position - 0.02) < 0.0001)
  }
}
