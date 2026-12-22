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

    context.translateBy(x: 0, y: CGFloat(context.height))
    context.scaleBy(x: scale, y: -scale)
    context.translateBy(x: -bounds.minX, y: -bounds.minY)
    draw(context)
    guard let image = context.makeImage() else {
      return nil
    }

    return Self(image: image, frame: bounds, scale: scale)
  }

  func crop(to portion: CGRect) -> Self? {
    let area = portion.integral.intersection(frame)
    let pixels = area.offsetBy(dx: -frame.minX, dy: -frame.minY)
      .applying(CGAffineTransform(scaleX: scale, y: scale))
    guard !area.isEmpty, let crop = image.cropping(to: pixels) else {
      return nil
    }

    return Self(image: crop, frame: area, scale: scale)
  }

  /// Empty room around the glyphs, so a blurred word spreads instead of ending at its box.
  func padded(by margin: CGFloat) -> Self {
    let area = frame.insetBy(dx: -margin, dy: -margin)
    guard let context = Self.context(for: area.size, scale: scale) else {
      return self
    }

    let place = CGRect(
      x: margin * scale,
      y: margin * scale,
      width: CGFloat(image.width),
      height: CGFloat(image.height)
    )
    context.draw(image, in: place)
    guard let image = context.makeImage() else {
      return self
    }

    return Self(image: image, frame: area, scale: scale)
  }

  /// Build the focus steps once, leaving interpolation and timing to Core Animation.
  func focusSteps() -> [CGImage] {
    let width = image.width
    let height = image.height
    guard let input = Self.context(for: frame.size, scale: scale) else {
      return [image]
    }

    input.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    var source = Self.buffer(for: input)
    defer { withExtendedLifetime(input) {} }
    var steps: [CGImage] = []
    let radii: [CGFloat] = [6, 4, 2, 1]
    for radius in radii {
      guard let output = Self.context(for: frame.size, scale: scale) else {
        continue
      }

      var destination = Self.buffer(for: output)
      let kernel = UInt32(min(Int(radius * scale), (min(width, height) - 1) / 2) * 2 + 1)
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
      if status == kvImageNoError, let blurred = output.makeImage() {
        steps.append(blurred)
      }
    }
    steps.append(image)
    return steps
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

  private static func buffer(for context: CGContext) -> vImage_Buffer {
    vImage_Buffer(
      data: context.data,
      height: vImagePixelCount(context.height),
      width: vImagePixelCount(context.width),
      rowBytes: context.bytesPerRow
    )
  }
}
