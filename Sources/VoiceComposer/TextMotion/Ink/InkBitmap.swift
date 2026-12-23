import Accelerate
import CoreGraphics
import Foundation

/// A view-sized glyph image. The text view owns all shaping, wrapping and line breaking.
struct InkBitmap {
  let image: CGImage
  let frame: CGRect
  let scale: CGFloat

  static func render(
    _ frame: CGRect,
    scale: CGFloat,
    draw: (CGContext) -> Void
  ) -> Self? {
    let bounds = frame.integral
    guard bounds.width > 0, bounds.height > 0,
      let context = context(for: bounds.size, scale: scale)
    else {
      return nil
    }

    useViewCoordinates(in: context, of: bounds, scale: scale)
    draw(context)

    guard let image = context.makeImage() else {
      return nil
    }

    return Self(image: image, frame: bounds, scale: scale)
  }

  func moved(from start: CGPoint, to end: CGPoint) -> Self {
    let place = frame.offsetBy(dx: end.x - start.x, dy: end.y - start.y)
    return Self(image: image, frame: place, scale: scale)
  }

  func erasing(_ rects: [CGRect]) -> Self {
    guard !rects.isEmpty, let context = Self.context(for: frame.size, scale: scale) else {
      return self
    }

    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    Self.useViewCoordinates(in: context, of: frame, scale: scale)
    rects.forEach(context.clear)

    guard let image = context.makeImage() else {
      return self
    }

    return Self(image: image, frame: frame, scale: scale)
  }

  /// Build the focus steps once, leaving interpolation and timing to Core Animation.
  func focusSteps() -> [CGImage] {
    // A wide blur has no detail to lose, so it needs one pixel per point.
    let wide = blurred(by: [6, 4, 2], scale: 1)
    let narrow = blurred(by: [1], scale: scale)
    return wide + narrow + [image]
  }
}

// MARK: - Blur

extension InkBitmap {
  private func blurred(by radii: [CGFloat], scale: CGFloat) -> [CGImage] {
    guard let input = Self.context(for: frame.size, scale: scale) else {
      return []
    }

    input.draw(image, in: CGRect(x: 0, y: 0, width: input.width, height: input.height))
    var source = Self.buffer(for: input)
    defer { withExtendedLifetime(input) {} }

    let shortest = min(input.width, input.height)

    return radii.compactMap { radius in
      guard let output = Self.context(for: frame.size, scale: scale) else {
        return nil
      }

      var destination = Self.buffer(for: output)
      let kernel = UInt32(min(Int(radius * scale), (shortest - 1) / 2) * 2 + 1)
      let status = vImageTentConvolve_ARGB8888(
        &source,
        &destination,
        nil,
        0,
        0,
        kernel,
        kernel,
        nil,
        vImage_Flags(kvImageEdgeExtend)
      )
      return status == kvImageNoError ? output.makeImage() : nil
    }
  }
}

// MARK: - Buffers

extension InkBitmap {
  private static func context(for size: CGSize, scale: CGFloat) -> CGContext? {
    CGContext(
      data: nil,
      width: Int(size.width * scale),
      height: Int(size.height * scale),
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
  }

  /// The same axes and origin as in the view that owns the text.
  private static func useViewCoordinates(in context: CGContext, of frame: CGRect, scale: CGFloat) {
    context.translateBy(x: 0, y: CGFloat(context.height))
    context.scaleBy(x: scale, y: -scale)
    context.translateBy(x: -frame.minX, y: -frame.minY)
  }

  private static func buffer(for context: CGContext) -> vImage_Buffer {
    vImage_Buffer(
      data: context.data,
      height: vImagePixelCount(context.height),
      width: vImagePixelCount(context.width),
      rowBytes: context.bytesPerRow
    )
  }
}
