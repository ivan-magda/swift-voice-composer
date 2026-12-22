import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
  typealias MotionView = NSView
#else
  import UIKit
  typealias MotionView = UIView
#endif

/// A run-loop source retains only the callback. Callers capture their view weakly.
@MainActor
final class ComposerDisplayLink {
  private var invalidate: (() -> Void)?

  var isRunning: Bool { invalidate != nil }

  isolated deinit {
    invalidate?()
  }

  func start(
    in view: MotionView,
    framesPerSecond: Float = 60,
    tick: @escaping @MainActor (CFTimeInterval) -> Void
  ) {
    guard !isRunning, view.window != nil else {
      return
    }

    let target = Receiver(tick)
    if #available(macOS 14, *) {
      let selector = #selector(Receiver.display(_:))
      #if os(macOS)
        let link = view.displayLink(target: target, selector: selector)
      #else
        let link: CADisplayLink
        #if compiler(>=6.4)
          if #available(iOS 27, macCatalyst 27, *),
            let sceneLink = view.window?.windowScene?.displayLink(
              target: target,
              selector: selector
            )
          {
            link = sceneLink
          } else {
            link = CADisplayLink(target: target, selector: selector)
          }
        #else
          link = CADisplayLink(target: target, selector: selector)
        #endif
      #endif

      link.preferredFrameRateRange = CAFrameRateRange(
        minimum: min(30, framesPerSecond),
        maximum: framesPerSecond,
        preferred: framesPerSecond
      )
      link.add(to: .main, forMode: .common)
      invalidate = { link.invalidate() }
    } else {
      let timer = Timer(
        timeInterval: 1 / Double(min(60, framesPerSecond)),
        target: target,
        selector: #selector(Receiver.fire(_:)),
        userInfo: nil,
        repeats: true
      )
      RunLoop.main.add(timer, forMode: .common)
      invalidate = { timer.invalidate() }
    }
  }

  func stop() {
    invalidate?()
    invalidate = nil
  }
}

// MARK: - Run loop

extension ComposerDisplayLink {
  @MainActor
  private final class Receiver {
    private let tick: @MainActor (CFTimeInterval) -> Void

    init(_ tick: @escaping @MainActor (CFTimeInterval) -> Void) {
      self.tick = tick
    }

    @available(macOS 14, *)
    @objc func display(_ link: CADisplayLink) {
      tick(link.targetTimestamp)
    }

    @objc func fire(_ timer: Timer) {
      tick(CACurrentMediaTime())
    }
  }
}
