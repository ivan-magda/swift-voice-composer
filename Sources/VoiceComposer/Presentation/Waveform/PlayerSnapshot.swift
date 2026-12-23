#if os(macOS)
  import AppKit

  extension ComposerSurface {
    var dustSource: NSView { playback }
    var dustRoot: CALayer? { layer }
    var dustParent: CALayer? { bubble.layer }
    var playerLayers: [CALayer] { [playback.layer].compactMap { $0 } }

    func snapshotPlayer() -> CGImage? {
      guard let buffer = playback.bitmapImageRepForCachingDisplay(in: playback.bounds) else {
        return nil
      }

      playback.cacheDisplay(in: playback.bounds, to: buffer)
      return buffer.cgImage
    }
  }
#else
  import UIKit

  extension ComposerSurface {
    var dustSource: UIView { track }
    var dustRoot: CALayer? { layer }
    var dustParent: CALayer? { bubble.layer }
    var playerLayers: [CALayer] { [track.layer, actions.play.layer] }

    /// The play button is a sibling, but its glyph belongs to the same capsule.
    func snapshotPlayer() -> CGImage? {
      let format = UIGraphicsImageRendererFormat()
      format.scale = traitCollection.displayScale
      format.preferredRange = .standard
      let renderer = UIGraphicsImageRenderer(bounds: track.bounds, format: format)

      return renderer.image { context in
        track.drawIgnited(in: context.cgContext, symbol: actions.play.configuration?.image)
      }.cgImage
    }
  }
#endif
