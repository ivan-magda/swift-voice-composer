import SwiftUI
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

  @Test
  func leavingTheScreenKeepsCharactersStillBeingComposed() async {
    // given
    var draft = "hello "
    // While SwiftUI removes a view, its binding reads back the value from before the write.
    let shown = draft
    let binding = Binding(
      get: { shown },
      set: { draft = $0 }
    )
    let coordinator = ComposerCoordinator { _ in }
    let session = VoiceComposerSession(media: MediaScript())
    let window = makeWindow()
    let container = ComposerContainer(frame: window.frame)
    let view = VoiceComposerView(overlayContainer: container, session: session)
    view.delegate = coordinator
    container.install(view, inset: .constant(0))
    attach(container, to: window)
    coordinator.update(view, text: binding, onError: nil) { _ in }
    await coordinator.pendingTextUpdate?.value
    compose("nihon", in: container)
    #expect(session.state.editor.isComposing)

    // when
    coordinator.dismantle(container)

    // then
    #expect(session.state.editor.text == "hello nihon")
    #expect(draft == "hello nihon")
    withExtendedLifetime(window) {}
  }
}

#if !os(macOS)
  // MARK: - Movement of the host

  extension ComposerContainerTests {
    @Test
    func thePanelTravelsWithTheBottomEdgeThatSwiftUIAnimates() throws {
      // given
      let window = makeWindow()
      let container = ComposerContainer(frame: window.bounds)
      let session = VoiceComposerSession(media: MediaScript())
      let view = VoiceComposerView(overlayContainer: container, session: session)
      container.install(view, inset: .constant(0))
      attach(container, to: window)
      container.layoutIfNeeded()

      // when
      container.layer.add(resize(by: 250, duration: 0.4), forKey: "bounds.size")
      container.frame.size.height -= 250
      container.layoutIfNeeded()

      // The keyboard turns back before the first resize has ended.
      container.layer.add(resize(by: -250, duration: 0.3), forKey: "bounds.size-2")
      container.frame.size.height += 250
      container.layoutIfNeeded()

      // then
      for view in container.subviews {
        let travels = (view.layer.animationKeys() ?? [])
          .compactMap { view.layer.animation(forKey: $0) as? CABasicAnimation }
          .filter { $0.keyPath == "position.y" }
        #expect(travels.map { $0.fromValue as? CGFloat } == [250, -250])
        #expect(travels.map(\.duration) == [0.4, 0.3])
      }

      #expect(container.subviews.count == 2)
    }

    private func resize(by height: CGFloat, duration: TimeInterval) -> CABasicAnimation {
      let animation = CABasicAnimation(keyPath: "bounds.size")
      animation.fromValue = CGSize(width: 0, height: height)
      animation.toValue = CGSize.zero
      animation.isAdditive = true
      animation.duration = duration
      return animation
    }
  }
#endif

// MARK: - Input method

extension ComposerContainerTests {
  #if os(macOS)
    private func makeWindow() -> NSWindow {
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 390, height: 600),
        styleMask: .borderless,
        backing: .buffered,
        defer: false
      )
      window.isReleasedWhenClosed = false
      return window
    }

    private func attach(_ container: ComposerContainer, to window: NSWindow) {
      window.contentView = container
    }

    private func compose(_ text: String, in container: ComposerContainer) {
      let field = container.subviews.compactMap { $0 as? ComposerSurface }.first?.field
      field?.setMarkedText(
        text,
        selectedRange: NSRange(location: text.utf16.count, length: 0),
        replacementRange: NSRange(location: NSNotFound, length: 0)
      )
    }
  #else
    private func makeWindow() -> UIWindow {
      UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
    }

    private func attach(_ container: ComposerContainer, to window: UIWindow) {
      window.addSubview(container)
    }

    private func compose(_ text: String, in container: ComposerContainer) {
      let field = container.subviews.compactMap { $0 as? ComposerSurface }.first?.field
      field?.setMarkedText(text, selectedRange: NSRange(location: text.utf16.count, length: 0))
    }
  #endif
}
