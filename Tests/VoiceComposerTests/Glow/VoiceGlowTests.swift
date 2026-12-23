import CoreGraphics
import Foundation
import Metal
import SwiftUI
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
    let attack = frame(of: model, at: 1.02)

    model.advance(to: 1.1)
    let peak = frame(of: model, at: 1.1)

    state.stage = .finishing
    model.update(state, at: 1.1)
    model.advance(to: 1.18)
    let release = frame(of: model, at: 1.18)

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

    var lighting = frame(of: model, at: 1)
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

// MARK: - Themes

extension VoiceGlowTests {
  /// The ring starts and ends at the middle of the left edge.
  @Test
  func colorRingHasNoSeamWhereItCloses() async throws {
    // given
    guard MTLCreateSystemDefaultDevice()?.hasUnifiedMemory == true else {
      return
    }

    let pipeline = try #require(await GlowPipeline.shared.value)
    let palette = GlowPalette(
      accent: .systemBlue,
      glow: [.systemRed, .systemGreen, .systemBlue],
      dark: true,
      highContrast: false
    )
    var model = GlowEnvelope()
    var state = ComposerState()
    state.stage = .recording
    state.voice = VoiceDraft(levels: [1])
    model.update(state, at: 0)
    for tick in 1...80 {
      model.advance(to: Double(tick) / 60)
    }

    // when
    let lighting = frame(of: model, at: 1.4, palette: palette)
    let pixels = try await render(lighting, ring: palette.ring, with: pipeline)

    // then
    let above = (46 * 256 + 22) * 4
    let below = (47 * 256 + 22) * 4
    #expect(pixels[above + 3] > 0)
    for channel in 0..<4 {
      #expect(abs(Int(pixels[above + channel]) - Int(pixels[below + channel])) < 12)
    }
  }

  /// White symbols and digits sit directly on this color.
  @Test(arguments: [VoiceComposerTheme.intelligence, .aurora, .sunset])
  func mainColorKeepsWhiteLabelsLegible(theme: VoiceComposerTheme) throws {
    // given
    let tint = try #require(theme.tint)

    // when
    let channels = GlowColor(tint).channels

    // then
    let linear = [channels.x, channels.y, channels.z].map { value in
      value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    let luminance = 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
    #expect(1.05 / (luminance + 0.05) >= 4.5)
  }
}

// MARK: - Offscreen field

extension VoiceGlowTests {
  private func frame(
    of model: GlowEnvelope,
    at time: Double,
    palette: GlowPalette = GlowPalette(accent: .systemBlue, dark: true, highContrast: false)
  ) -> GlowFrame {
    model.frame(
      at: time,
      size: CGSize(width: 256, height: 94),
      radius: 23,
      palette: palette.tones,
      reduced: false
    )
  }

  private func render(
    _ frame: GlowFrame,
    ring: [SIMD4<Float>] = [],
    with shader: GlowPipeline
  ) async throws -> [UInt8] {
    let description = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm,
      width: 256,
      height: 94,
      mipmapped: false
    )
    description.storageMode = .shared
    description.usage = .renderTarget
    let texture = try #require(shader.queue.device.makeTexture(descriptor: description))
    let command = try #require(shader.encode(frame, ring: ring, to: texture))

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
