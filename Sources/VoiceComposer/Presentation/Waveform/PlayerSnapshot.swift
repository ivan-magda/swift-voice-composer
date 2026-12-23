#if os(macOS)
  import AppKit

  extension ComposerSurface {
    var dustSource: NSView { playback }
    var dustRoot: CALayer? { layer }
    var dustParent: CALayer? { bubble.layer }
    var playerLayers: [CALayer] { [playback.layer].compactMap { $0 } }

    func snapshotPlayer() -> CGImage? {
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

      let font = ComposerButton.playbackFont
      track.drawIgnited(
        in: playback.bounds,
        digits: NSAttributedString(
          string: buttons.play.title.trimmingCharacters(in: .whitespaces),
          attributes: [.font: font, .foregroundColor: NSColor.white]
        ),
        // Playback stops before the player leaves.
        symbol: NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)?
          .withSymbolConfiguration(.init(paletteColors: [.white]))
      )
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
    func snapshotPlayer() -> CGImage? {
      let format = UIGraphicsImageRendererFormat()
      format.scale = traitCollection.displayScale
      format.preferredRange = .standard
      let renderer = UIGraphicsImageRenderer(bounds: track.bounds, format: format)

      return renderer.image { context in
        track.drawIgnited(in: context.cgContext, symbol: playSymbol)
      }.cgImage
    }
  }
#endif
