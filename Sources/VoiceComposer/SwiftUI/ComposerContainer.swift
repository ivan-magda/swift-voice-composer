import SwiftUI

#if os(macOS)
  import AppKit
  typealias ComposerContainerView = NSView
#else
  import UIKit
  typealias ComposerContainerView = UIView
#endif

/// The transcript lives above the bar, so both must be inside the hit-test region.
final class ComposerContainer: ComposerContainerView {
  private(set) var composer: VoiceComposerView?
  private var measuredHeight: CGFloat?
  private var inset: Binding<CGFloat>?
  #if !os(macOS)
    private var lastPosition: CGFloat?
  #endif

  func install(_ composer: VoiceComposerView, inset: Binding<CGFloat>) {
    self.composer = composer
    self.inset = inset

    composer.translatesAutoresizingMaskIntoConstraints = false
    addSubview(composer)
    #if os(macOS)
      let bottom = bottomAnchor
    #else
      // SwiftUI moves an embedded view past the keyboard at once. The guide travels with it.
      let bottom = keyboardLayoutGuide.topAnchor
    #endif

    NSLayoutConstraint.activate([
      composer.leadingAnchor.constraint(equalTo: leadingAnchor),
      composer.trailingAnchor.constraint(equalTo: trailingAnchor),
      composer.bottomAnchor.constraint(equalTo: bottom),
    ])
  }

  func detach() {
    inset = nil
    // Leaving the window commits unfinished input, which the binding must still receive.
    composer?.removeFromSuperview()
    composer?.delegate = nil
    composer = nil
  }

  #if os(macOS)
    override func layout() {
      super.layout()
      measureBar()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
      let hit = super.hitTest(point)
      return hit === self ? nil : hit
    }
  #else
    override func layoutSubviews() {
      super.layoutSubviews()
      settleAfterLift()
      measureBar()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
      let hit = super.hitTest(point, with: event)
      return hit === self ? nil : hit
    }
  #endif
}

#if !os(macOS)
  // MARK: - Keyboard

  extension ComposerContainer {
    /// Some layouts lift the whole container above the keyboard after the guide has already
    /// moved the panel. The rest of that first movement would push the panel out of its place.
    private func settleAfterLift() {
      let position = convert(bounds.origin, to: nil).y
      let lifted = lastPosition.map { $0 != position } ?? false
      lastPosition = position
      guard lifted, UIView.inheritedAnimationDuration == 0 else {
        return
      }

      for view in subviews {
        for layer in [view.layer] + view.subviews.map(\.layer) {
          layer.removeAnimation(forKey: "position")
          layer.removeAnimation(forKey: "bounds.size")
        }
      }
    }
  }
#endif

// MARK: - Bar height

extension ComposerContainer {
  private func measureBar() {
    guard let height = composer?.bounds.height, height != measuredHeight else {
      return
    }

    measuredHeight = height

    // Publish only the most recent measurement, outside the current layout pass.
    Task { @MainActor [weak self] in
      guard self?.measuredHeight == height else {
        return
      }
      self?.inset?.wrappedValue = height
    }
  }
}
