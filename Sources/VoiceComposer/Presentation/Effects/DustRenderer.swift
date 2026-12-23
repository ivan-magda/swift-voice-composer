import CoreGraphics
import Dispatch
import Foundation
import Metal
import QuartzCore
import os

/// One textured draw for the entire player. Only the clock changes between frames.
@MainActor
final class DustRenderer {
  private static var pipeline: Pipeline?
  private static var didRequestPipeline = false

  private let worker = DispatchQueue(
    label: "VoiceComposer.Dust",
    qos: .userInteractive,
    autoreleaseFrequency: .workItem
  )
  private let pending = OSAllocatedUnfairLock(initialState: Optional<Frame>.none)
  private let shader: Pipeline
  private let surface: Surface
  private var frame: Frame
  private(set) var presented = false

  var layer: CALayer { surface.layer }

  /// Compile once while recording, without making the transition wait on Metal.
  static func prepare() {
    guard !didRequestPipeline else {
      return
    }

    didRequestPipeline = true
    Task {
      pipeline = await Pipeline.compile()
    }
  }

  init?(picture: PlayerPicture, size: CGSize) {
    guard let pipeline = Self.pipeline,
      let ignited = pipeline.texture(for: picture.ignited),
      let settled = pipeline.texture(for: picture.settled)
    else {
      return nil
    }

    shader = pipeline
    frame = Frame(size: size)

    let layer = CAMetalLayer()
    let scale = CGFloat(picture.ignited.width) / size.width
    let rect = frame.bounds

    layer.device = pipeline.queue.device
    layer.isOpaque = false
    layer.contentsScale = scale
    layer.frame = rect
    layer.drawableSize = CGSize(
      width: ceil(rect.width * scale),
      height: ceil(rect.height * scale)
    )

    surface = Surface(layer: layer, textures: [ignited, settled])
  }

  isolated deinit {
    pending.withLock { $0 = nil }
  }

  func draw(at time: TimeInterval, cooling: Double) {
    frame.clock = Float(time)
    frame.cooling = Float(cooling)

    // Waiting for the next drawable can block. Keep one request on the render queue,
    // replacing its timestamp with the latest visible frame, even on reversal.
    let submit = pending.withLock { [frame] request in
      let idle = request == nil
      request = frame
      return idle
    }

    guard submit else {
      return
    }

    worker.async { [weak self, pending, shader, surface, presented] in
      guard self != nil else {
        return
      }

      let drawable = surface.layer.nextDrawable()
      let latest = pending.withLock { request in
        defer { request = nil }
        return request
      }

      guard let drawable, let latest,
        let buffer = shader.encode(latest, textures: surface.textures, into: drawable)
      else {
        return
      }

      if !presented {
        buffer.addCompletedHandler { [weak self] command in
          guard command.status == .completed else {
            return
          }

          Task { @MainActor in
            self?.presented = true
          }
        }
      }

      buffer.present(drawable)
      buffer.commit()
    }
  }
}

// MARK: - Metal resources

extension DustRenderer {
  /// The main actor configures both objects before handoff. Only the serial worker
  /// requests drawables and reads the immutable textures. Layout moves the parent,
  /// never resizing the render target while the worker is using it.
  private struct Surface: @unchecked Sendable {
    let layer: CAMetalLayer
    let textures: [any MTLTexture]
  }

  /// Matches DustFrame in VoiceDust.metal.txt. Dimensions are in points.
  private struct Frame: Sendable {
    var size: SIMD2<Float>
    var margin = SIMD2<Float>(74, 124)
    var canvas: SIMD2<Float>
    var grid: SIMD2<UInt32>
    var clock: Float = 0
    var cooling: Float = 0

    var bounds: CGRect {
      CGRect(
        x: -CGFloat(margin.x),
        y: -CGFloat(margin.y),
        width: CGFloat(canvas.x),
        height: CGFloat(canvas.y)
      )
    }

    init(size: CGSize) {
      self.size = SIMD2(Float(size.width), Float(size.height))
      canvas = self.size + margin + SIMD2(74, 20)
      grid = SIMD2(UInt32(size.width.rounded()), UInt32(size.height.rounded()))
    }
  }

  private struct Pipeline: Sendable {
    let queue: any MTLCommandQueue
    let program: any MTLRenderPipelineState

    @concurrent
    static func compile() async -> Pipeline? {
      guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
        let url = Bundle.module.url(forResource: "VoiceDust.metal", withExtension: "txt"),
        let source = try? String(contentsOf: url, encoding: .utf8),
        let library = try? await device.makeLibrary(source: source, options: nil)
      else {
        return nil
      }

      let descriptor = MTLRenderPipelineDescriptor()
      descriptor.vertexFunction = library.makeFunction(name: "voiceDustVertex")
      descriptor.fragmentFunction = library.makeFunction(name: "voiceDustFragment")

      let target = descriptor.colorAttachments[0]
      target?.pixelFormat = .bgra8Unorm
      target?.isBlendingEnabled = true
      target?.sourceRGBBlendFactor = .one
      target?.sourceAlphaBlendFactor = .one
      target?.destinationRGBBlendFactor = .oneMinusSourceAlpha
      target?.destinationAlphaBlendFactor = .oneMinusSourceAlpha

      guard let program = try? await device.makeRenderPipelineState(descriptor: descriptor) else {
        return nil
      }

      return Pipeline(queue: queue, program: program)
    }

    func encode(
      _ frame: Frame,
      textures: [any MTLTexture],
      into drawable: any CAMetalDrawable
    ) -> (any MTLCommandBuffer)? {
      guard let buffer = queue.makeCommandBuffer() else {
        return nil
      }

      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = drawable.texture
      pass.colorAttachments[0].loadAction = .clear
      pass.colorAttachments[0].storeAction = .store
      pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0)

      guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else {
        return nil
      }

      var frame = frame
      encoder.setRenderPipelineState(program)
      encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
      encoder.setFragmentTextures(textures, range: 0..<textures.count)

      encoder.drawPrimitives(
        type: .triangleStrip,
        vertexStart: 0,
        vertexCount: 4,
        instanceCount: Int(frame.grid.x * frame.grid.y)
      )
      encoder.endEncoding()

      return buffer
    }

    func texture(for image: CGImage) -> (any MTLTexture)? {
      let width = image.width
      let height = image.height
      let descriptor = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .rgba8Unorm,
        width: width,
        height: height,
        mipmapped: false
      )
      descriptor.usage = .shaderRead

      // UIKit can produce wide-color images and AppKit may use a different byte order.
      guard let texture = queue.device.makeTexture(descriptor: descriptor),
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
          data: nil,
          width: width,
          height: height,
          bitsPerComponent: 8,
          bytesPerRow: width * 4,
          space: colorSpace,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ),
        let pixels = context.data
      else {
        return nil
      }

      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      texture.replace(
        region: MTLRegionMake2D(0, 0, width, height),
        mipmapLevel: 0,
        withBytes: pixels,
        bytesPerRow: context.bytesPerRow
      )
      return texture
    }
  }
}
