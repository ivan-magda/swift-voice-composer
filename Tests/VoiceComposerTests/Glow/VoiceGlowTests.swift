import CoreGraphics
import Foundation
import Metal
import Testing

@testable import VoiceComposer

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@MainActor
struct VoiceGlowTests {
  @Test
  func preparationDoesNotStartThePulseAndPauseReleasesIt() {
    // given
    var model = GlowEnvelope()
    var state = ComposerState()
    state.stage = .preparing
    model.update(state, at: 0)
    #expect(model.isIdle)

    // when
    state.stage = .recording
    state.voice = VoiceDraft(levels: [1])
    model.update(state, at: 1)
    model.advance(to: 1.02)
    let attack = frame(model, at: 1.02)
    model.advance(to: 1.1)
    let peak = frame(model, at: 1.1)
    state.stage = .finishing
    model.update(state, at: 1.1)
    model.advance(to: 1.18)
    let release = frame(model, at: 1.18)

    // then
    #expect(attack.azure.z < peak.azure.z)
    #expect(peak.dynamics.y > 0.65)
    #expect(release.dynamics.y > 0.45)
    #expect(release.dynamics.y < peak.dynamics.y)
    for tick in 1...120 {
      model.advance(to: 1.18 + Double(tick) / 60)
    }
    #expect(model.isIdle)
  }

  @Test
  func processingRetainsOneClockUntilTheRevealEnds() {
    // given
    var model = GlowEnvelope()
    var state = ComposerState()
    state.stage = .editing
    let id = UUID()
    state.editor.request = id
    model.update(state, at: 2)

    // when
    state.editor.request = nil
    state.editor.reveal = Suggestion(id: id, text: "At seven.")
    model.update(state, at: 2.4)

    // then
    #expect(model.sheenEpoch == 2)
    state.editor.finishReveal()
    model.update(state, at: 3.2)
    #expect(model.sheenEpoch == nil)
  }

  @Test
  func lightPoolHasNoHardSeamWhereNearestEdgeChanges() async throws {
    // given
    guard MTLCreateSystemDefaultDevice()?.hasUnifiedMemory == true else {
      return
    }

    let pipeline = try #require(await GlowPipeline.shared.value)
    var model = GlowEnvelope()
    var state = ComposerState()
    state.stage = .recording
    state.voice = VoiceDraft(levels: [1])
    model.update(state, at: 0)
    for tick in 1...60 {
      model.advance(to: Double(tick) / 60)
    }

    var lighting = frame(model, at: 1)
    lighting.azure = SIMD4(128, 24, 1.2, 36)
    lighting.violet.z = 0
    lighting.ice.z = 0

    // when
    let pixels = try await render(lighting, with: pipeline)

    // then
    let above = pixels[(46 * 256 + 128) * 4 + 3]
    let below = pixels[(47 * 256 + 128) * 4 + 3]
    #expect(above > 0)
    #expect(abs(Int(above) - Int(below)) < 20)
  }
}

// MARK: - Offscreen field

extension VoiceGlowTests {
  private func frame(_ model: GlowEnvelope, at time: Double) -> GlowFrame {
    model.frame(
      at: time,
      size: CGSize(width: 256, height: 94),
      radius: 23,
      palette: GlowPalette(accent: .systemBlue, dark: true, highContrast: false),
      reduced: false
    )
  }

  private func render(_ frame: GlowFrame, with shader: GlowPipeline) async throws -> [UInt8] {
    let description = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm,
      width: 256,
      height: 94,
      mipmapped: false
    )
    description.storageMode = .shared
    description.usage = .renderTarget
    let texture = try #require(shader.queue.device.makeTexture(descriptor: description))
    let command = try #require(shader.encode(frame, to: texture))

    await withCheckedContinuation { continuation in
      command.addCompletedHandler { _ in continuation.resume() }
      command.commit()
    }
    try #require(command.status == .completed)

    var bytes = [UInt8](repeating: 0, count: 256 * 94 * 4)
    texture.getBytes(
      &bytes,
      bytesPerRow: 256 * 4,
      from: MTLRegionMake2D(0, 0, 256, 94),
      mipmapLevel: 0
    )
    return bytes
  }
}
