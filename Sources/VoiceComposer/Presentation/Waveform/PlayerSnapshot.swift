#if os(macOS)
  import AppKit

  extension ComposerSurface {
    var dustSource: NSView { playback }
    var dustRoot: CALayer? { layer }
    var dustParent: CALayer? { bubble.layer }
    var playerLayers: [CALayer] { [playback.layer].compactMap { $0 } }

    func snapshotPlayer() -> PlayerPicture? {
      guard let ignited = picturePlayer(ignited: true),
        let settled = picturePlayer(ignited: false)
      else {
        return nil
      }

      return PlayerPicture(ignited: ignited, settled: settled)
    }

    private func picturePlayer(ignited: Bool) -> CGImage? {
      let scale = window?.backingScaleFactor ?? 2
      let size = playback.bounds.size
      guard
        let context = CGContext(
          data: nil,
          width: Int(ceil(size.width * scale)),
          height: Int(ceil(size.height * scale)),
          bitsPerComponent: 8,
          bytesPerRow: 0,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        )
      else {
        return nil
      }

      // The player counts from its top, like the rest of the panel.
      context.translateBy(x: 0, y: size.height * scale)
      context.scaleBy(x: scale, y: -scale)

      NSGraphicsContext.saveGraphicsState()
      defer { NSGraphicsContext.restoreGraphicsState() }
      NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)

      effectiveAppearance.performAsCurrentDrawingAppearance {
        track.draw(in: playback.bounds, over: buttons.play, ignited: ignited)
      }

      return context.makeImage()
    }
  }
#else
  import UIKit

  extension ComposerSurface {
    var dustSource: UIView { track }
    var dustRoot: CALayer? { layer }
    var dustParent: CALayer? { bubble.layer }
    var playerLayers: [CALayer] { [track.layer, actions.play.layer] }

    private var playSymbol: UIImage? {
      let button = actions.play.configuration
      return UIImage(
        systemName: "play.fill",
        withConfiguration: button?.preferredSymbolConfigurationForImage
      )
    }

    /// The play button is a sibling, but its glyph belongs to the same capsule.
    func snapshotPlayer() -> PlayerPicture? {
      guard let ignited = picturePlayer(ignited: true),
        let settled = picturePlayer(ignited: false)
      else {
        return nil
      }

      return PlayerPicture(ignited: ignited, settled: settled)
    }

    private func picturePlayer(ignited: Bool) -> CGImage? {
      let format = UIGraphicsImageRendererFormat()
      format.scale = traitCollection.displayScale
      format.preferredRange = .standard
      let renderer = UIGraphicsImageRenderer(bounds: track.bounds, format: format)

      return renderer.image { context in
        track.draw(in: context.cgContext, symbol: playSymbol, ignited: ignited)
      }.cgImage
    }
  }
#endif
