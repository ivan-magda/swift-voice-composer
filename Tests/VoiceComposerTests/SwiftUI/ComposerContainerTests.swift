import Testing

@testable import VoiceComposer

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@MainActor
struct ComposerContainerTests {
  @Test
  func overlayRoutesHitsToTheCardAndLetsTheDocumentHandleEmptySpace() {
    // given
    let container = ComposerContainer(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
    let card = ComposerContainerView(frame: CGRect(x: 12, y: 90, width: 296, height: 88))
    container.addSubview(card)

    // when
    let inside = CGPoint(x: 160, y: 95)
    let outside = CGPoint(x: 160, y: 240)
    #if os(macOS)
      let cardHit = container.hitTest(inside)
      let documentHit = container.hitTest(outside)
    #else
      let cardHit = container.hitTest(inside, with: nil)
      let documentHit = container.hitTest(outside, with: nil)
    #endif

    // then
    #expect(cardHit === card)
    #expect(documentHit == nil)
  }
}
