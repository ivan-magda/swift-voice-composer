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
    private var lastPlace: (bottom: CGFloat, height: CGFloat)?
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
      followHost()
      measureBar()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
      let hit = super.hitTest(point, with: event)
      return hit === self ? nil : hit
    }
  #endif
}

#if !os(macOS)
  // MARK: - Movement of the host

  extension ComposerContainer {
    /// Some layouts lift or resize the whole container after the keyboard guide has already
    /// moved the panel. The rest of that first movement would push the panel out of its place.
    private func followHost() {
      let height = bounds.height
      let bottom = convert(CGPoint(x: 0, y: bounds.maxY), to: nil).y
      let previous = lastPlace
      lastPlace = (bottom, height)

      guard let previous, previous.bottom != bottom, UIView.inheritedAnimationDuration == 0 else {
        return
      }

      for layer in subviews.map(\.layer) {
        for key in layer.animationKeys() ?? []
        where key.hasPrefix("position") || key.hasPrefix("bounds") {
          layer.removeAnimation(forKey: key)
        }
      }

      carryPanel()
    }

    /// SwiftUI animates the size of the container around contents that are already in place.
    /// The panel stands on the bottom edge, so it has to travel with that edge. When the keyboard
    /// turns back halfway, the first resize is still running under the second one.
    private func carryPanel() {
      for key in layer.animationKeys() ?? [] where key.hasPrefix("bounds.size") {
        guard let resizing = layer.animation(forKey: key) as? CABasicAnimation,
          resizing.isAdditive,
          let change = resizing.fromValue as? NSValue,
          let travel = resizing.copy() as? CABasicAnimation
        else {
          continue
        }

        travel.delegate = nil
        travel.keyPath = "position.y"
        travel.fromValue = change.cgSizeValue.height
        travel.toValue = 0

        for view in subviews {
          view.layer.add(travel, forKey: "composerHost." + key)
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
