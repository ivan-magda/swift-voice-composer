#if canImport(UIKit)
  import Testing
  import UIKit

  @testable import VoiceComposer

  @MainActor
  struct PanelVisibilityTests {
    @Test func hidingAnAncestorPausesCaptureAndHidesTheSeparateOverlay() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 660))
      let container = UIView(frame: window.bounds)
      let bar = UIView(frame: container.bounds)
      let holder = UIView(frame: bar.bounds)
      let session = VoiceComposerSession(media: MediaScript())
      let panel = VoiceComposerView(overlayContainer: container, session: session)
      window.addSubview(container)
      container.addSubview(bar)
      bar.addSubview(holder)
      holder.addSubview(panel)
      let surface = try #require(container.subviews.compactMap { $0 as? ComposerSurface }.first)
      session.send(.action(.capture(.start)))
      try #require(session.phase == .recording)
      surface.layoutIfNeeded()

      // when
      bar.isHidden = true

      // then
      #expect(panel.window === window)
      #expect(session.phase == .reviewing)
      #expect(session.state.offersPlayback)
      #expect(session.observer == nil)
      #expect(surface.isHidden)

      bar.isHidden = false
      #expect(session.observer === panel)
      #expect(!surface.isHidden)
      #expect(session.phase == .reviewing)

      // The panel returns at rest instead of replaying the pause nobody saw.
      let coolingRed = surface.actions.capture.layer.sublayers?.contains { $0 is CAGradientLayer }
      #expect(coolingRed == false)
    }

    @Test func showingAnOldBarCannotTakeBackTheSession() throws {
      // given
      let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 660))
      let container = UIView(frame: window.bounds)
      let oldBar = UIView(frame: container.bounds)
      let session = VoiceComposerSession(media: MediaScript())
      window.addSubview(container)
      container.addSubview(oldBar)
      oldBar.isHidden = true
      oldBar.addSubview(VoiceComposerView(overlayContainer: container, session: session))
      try #require(session.observer == nil)

      let replacement = VoiceComposerView(overlayContainer: container, session: session)
      container.addSubview(replacement)
      session.send(.action(.capture(.start)))

      // when
      oldBar.isHidden = false

      // then
      #expect(session.observer === replacement)
      #expect(session.phase == .recording)
      withExtendedLifetime(window) {}
    }
  }
#endif
