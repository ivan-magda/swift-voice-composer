import CoreGraphics
import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// The snapshot outlives the animation but never the right to return to the player.
@MainActor
final class WaveformParticles {
  private static let concealment = "voiceComposer.assembling"

  private let clock = ComposerDisplayLink()
  private var picture: CGImage?
  private var canvas: CALayer?
  /// The assembled picture stays under the player until its own colors are back.
  private var embers: CALayer?
  private var renderer: DustRenderer?
  private var concealed: [CALayer] = []
  private var timeline = DustTimeline()
  private var anchor = CGRect.zero
  private var surfaceBounds = CGRect.zero

  isolated deinit {
    cancel()
  }

  func update(_ state: ComposerState) {
    let recording = state.stage == .recording
    if (state.showsPlayer || recording) && !reducedMotion {
      DustRenderer.prepare()
    }

    guard picture != nil else {
      return
    }

    let newTake = recording || state.stage == .preparing
    if state.voice == nil || newTake || reducedMotion {
      cancel()
    }
  }

  func cancel() {
    finish()
    clearEmbers()
    picture = nil
  }

  func move(in surface: ComposerSurface, returning: Bool) {
    guard visible(surface), !reducedMotion else {
      cancel()
      return
    }

    if canvas == nil {
      guard install(in: surface, returning: returning) else {
        return
      }

      timeline = DustTimeline(
        duration: renderer == nil ? 0.21 : 0.61,
        returning: returning
      )
    }

    timeline.returning = returning
    clearEmbers()

    if returning {
      concealPlayer(in: surface)
    } else {
      showPlayer()
    }

    reanchor(in: surface)
    guard !clock.isRunning else {
      return
    }

    draw(in: surface)
    clock.start(in: surface, framesPerSecond: 120) { [weak self, weak surface] timestamp in
      guard let self else {
        return
      }

      guard let surface, visible(surface), !reducedMotion else {
        cancel()
        return
      }

      if timeline.advance(to: timestamp) {
        if timeline.returning {
          coolDown()
        }

        finish()
      } else {
        draw(in: surface)
      }
    }
  }

  func reanchor(in surface: ComposerSurface) {
    guard canvas != nil else {
      return
    }

    if timeline.returning {
      let player = surface.dustSource
      anchor = player.convert(player.bounds, to: surface)
      surfaceBounds = surface.bounds
    }
  }
}

// MARK: - Visual handoff

extension WaveformParticles {
  private func install(in surface: ComposerSurface, returning: Bool) -> Bool {
    let source = surface.dustSource
    guard source.bounds.width >= 1, source.bounds.height >= 1 else {
      return false
    }

    anchor = source.convert(source.bounds, to: surface)
    surfaceBounds = surface.bounds
    if !returning {
      picture = surface.snapshotPlayer()
    }

    guard let picture, let parent = surface.dustParent else {
      return false
    }

    let stage = CALayer()
    stage.bounds.size = anchor.size
    stage.contentsScale = CGFloat(picture.width) / anchor.width
    parent.insertSublayer(stage, at: 0)
    canvas = stage

    renderer = DustRenderer(image: picture, size: anchor.size)
    if let renderer {
      stage.addSublayer(renderer.layer)
      if !returning {
        stage.contents = picture
      }
    } else {
      // A soft edge wipe still follows the same direction without Metal.
      let mask = CAGradientLayer()
      mask.frame = stage.bounds
      mask.colors = [CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 1)]
      stage.contents = picture
      stage.mask = mask
    }

    return true
  }

  private func draw(in surface: ComposerSurface) {
    guard let canvas, let parent = canvas.superlayer, let root = surface.dustRoot else {
      cancel()
      return
    }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    // Cancel the card's motion, keeping the disintegrating player at its own screen position.
    let base = root.presentation() ?? root
    let card = parent.presentation() ?? parent
    let origin = CGPoint(
      x: anchor.midX + base.bounds.midX - surfaceBounds.midX,
      y: anchor.midY + base.bounds.maxY - surfaceBounds.maxY
    )
    canvas.position = card.convert(origin, from: base)
    canvas.setAffineTransform(
      CGAffineTransform(
        scaleX: anchor.width / canvas.bounds.width,
        y: anchor.height / canvas.bounds.height
      )
    )

    if let renderer {
      // The two exact endpoints are a static snapshot and an empty layer.
      // Allocate a drawable only once the display link advances into the sweep.
      guard timeline.position > 0 && timeline.position < timeline.duration else {
        return
      }

      renderer.draw(at: timeline.position)
      if renderer.presented {
        canvas.contents = nil
      }
    } else if let mask = canvas.mask as? CAGradientLayer {
      let edge = timeline.position / timeline.duration * 1.35
      mask.startPoint = CGPoint(x: edge - 0.35, y: 0.5)
      mask.endPoint = CGPoint(x: edge, y: 0.5)
    }
  }

  private func concealPlayer(in surface: ComposerSurface) {
    concealed = surface.playerLayers

    let hold = CABasicAnimation(keyPath: "opacity")
    hold.fromValue = 0
    hold.toValue = 0
    hold.duration = timeline.duration
    // The layer may be shown a frame before the animation begins.
    hold.fillMode = .both

    for layer in concealed {
      layer.add(hold, forKey: Self.concealment)
    }
  }

  private func showPlayer() {
    for layer in concealed {
      layer.removeAnimation(forKey: Self.concealment)
    }

    concealed.removeAll()
  }

  private func clearEmbers() {
    embers?.removeFromSuperlayer()
    embers = nil
  }

  /// The particles assemble the player in the light of the theme. It fades to the pale one.
  private func coolDown() {
    guard let canvas, let picture, let parent = canvas.superlayer else {
      return
    }

    let still = CALayer()
    still.bounds = canvas.bounds
    still.position = canvas.position
    still.setAffineTransform(canvas.affineTransform())
    still.contentsScale = canvas.contentsScale
    still.contents = picture
    parent.insertSublayer(still, at: 0)
    clearEmbers()
    embers = still

    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0
    fade.toValue = 1
    fade.duration = 0.26
    fade.fillMode = .backwards

    let decay = CABasicAnimation(keyPath: "opacity")
    decay.fromValue = 1
    decay.toValue = 0
    decay.duration = 0.32
    // It holds its light while the player comes back over it.
    decay.timingFunction = CAMediaTimingFunction(name: .easeIn)

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    CATransaction.setCompletionBlock { [weak still] in
      still?.removeFromSuperlayer()
    }

    still.opacity = 0
    still.add(decay, forKey: "voiceComposer.cooling")
    for layer in concealed {
      layer.add(fade, forKey: "voiceComposer.cooling")
    }

    CATransaction.commit()
  }

  private func finish() {
    clock.stop()
    showPlayer()
    canvas?.removeFromSuperlayer()
    canvas = nil
    renderer = nil
    if timeline.returning {
      picture = nil
    }
  }
}

// MARK: - Visibility

extension WaveformParticles {
  private var reducedMotion: Bool {
    #if os(macOS)
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #else
      UIAccessibility.isReduceMotionEnabled
    #endif
  }

  private func visible(_ surface: ComposerSurface) -> Bool {
    guard let window = surface.window else {
      return false
    }

    #if os(macOS)
      return window.occlusionState.contains(.visible) && !surface.isHiddenOrHasHiddenAncestor
    #else
      var ancestor: UIView? = surface
      while let view = ancestor {
        guard !view.isHidden, view.alpha > 0.01 else {
          return false
        }

        ancestor = view.superview
      }

      return window.bounds.intersects(surface.convert(surface.bounds, to: window))
    #endif
  }
}

/// Absolute progress is independent of frame rate. Reversal only changes the sign of the next step.
struct DustTimeline {
  let duration: TimeInterval
  var returning: Bool
  private(set) var position: TimeInterval
  private var previous: TimeInterval?

  init(duration: TimeInterval = 0.61, returning: Bool = false) {
    self.duration = duration
    self.returning = returning
    position = returning ? duration : 0
  }

  mutating func advance(to timestamp: TimeInterval) -> Bool {
    // First keyboard focus can delay the first visible frame. Start on that frame.
    let step = max(0, timestamp - (previous ?? timestamp))
    previous = timestamp

    if returning {
      position = max(0, position - step * 1.4)
      return position == 0
    }

    position = min(duration, position + step)
    return position == duration
  }
}
