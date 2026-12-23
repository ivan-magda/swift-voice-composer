import CoreGraphics
import Foundation
import Metal
import QuartzCore

/// The source is a resource so package clients don't need Xcode's optional Metal compiler.
struct GlowPipeline: Sendable {
  static let shared = Task { @concurrent in
    try? GlowPipeline()
  }

  let queue: any MTLCommandQueue
  private let pipeline: any MTLRenderPipelineState

  private init?() throws {
    guard let device = MTLCreateSystemDefaultDevice(),
      let queue = device.makeCommandQueue(),
      let url = Bundle.module.url(forResource: "VoiceGlow.metal", withExtension: "txt")
    else {
      return nil
    }

    let source = try String(contentsOf: url, encoding: .utf8)
    let library = try device.makeLibrary(source: source, options: nil)

    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "voiceGlowVertex")
    descriptor.fragmentFunction = library.makeFunction(name: "voiceGlowFragment")
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm

    self.pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    self.queue = queue
  }

  func encode(
    _ frame: GlowFrame,
    ring: [SIMD4<Float>] = [],
    to texture: any MTLTexture
  ) -> (any MTLCommandBuffer)? {
    guard let buffer = queue.makeCommandBuffer() else {
      return nil
    }

    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = texture
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store

    guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else {
      return nil
    }

    var uniforms = frame
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout<GlowFrame>.stride, index: 0)

    // Metal rejects an empty binding. The shader reads the length from the tones.
    let stops = ring.isEmpty ? [.zero] : ring
    encoder.setFragmentBytes(
      stops,
      length: MemoryLayout<SIMD4<Float>>.stride * stops.count,
      index: 1
    )

    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()

    return buffer
  }
}

/// Keep the last visible frame if the compositor is behind. One of the three drawables must
/// stay free so acquiring the next frame won't stall text input on the main thread.
@MainActor
final class GlowRenderer {
  let surface = CAMetalLayer()
  private let pipeline: GlowPipeline
  private var pending = 0

  init(pipeline: GlowPipeline) {
    self.pipeline = pipeline
    surface.device = pipeline.queue.device
    surface.pixelFormat = .bgra8Unorm
    surface.isOpaque = false
    surface.framebufferOnly = true
    surface.maximumDrawableCount = 3
  }

  func draw(_ frame: GlowFrame, ring: [SIMD4<Float>], target: CGSize, scale: CGFloat) -> Bool {
    guard pending < 2 else {
      return true
    }

    // Render for the presentation layer, allocate for the destination only once per reflow.
    surface.frame = CGRect(origin: .zero, size: frame.size)
    let pixels = CGSize(width: ceil(target.width * scale), height: ceil(target.height * scale))
    if pixels != surface.drawableSize {
      surface.drawableSize = pixels
    }

    guard let drawable = surface.nextDrawable(),
      let buffer = pipeline.encode(frame, ring: ring, to: drawable.texture)
    else {
      return false
    }

    pending += 1
    #if targetEnvironment(simulator)
      buffer.addCompletedHandler { [weak self] _ in
        Task { @MainActor in self?.pending -= 1 }
      }
    #else
      drawable.addPresentedHandler { [weak self] _ in
        Task { @MainActor in self?.pending -= 1 }
      }
    #endif

    buffer.present(drawable)
    buffer.commit()
    return true
  }
}
