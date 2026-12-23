import CoreGraphics
import Foundation

/// Matches the float4 slots consumed by voiceGlowFragment.
struct GlowFrame {
  typealias Vector = SIMD4<Float>

  var field: Vector
  var dynamics: Vector
  var effect: Vector
  var azure: Vector
  var violet: Vector
  var ice: Vector
  var front: Vector
  var echo: Vector
  var palette: GlowTones

  var size: CGSize {
    CGSize(width: CGFloat(field.x), height: CGFloat(field.y))
  }

  var fieldRect: CGRect {
    CGRect(origin: .zero, size: size).insetBy(dx: CGFloat(field.w), dy: CGFloat(field.w))
  }
}

/// The velocity and phase of each highlight persist through reflow and interrupted fades.
struct GlowEnvelope {
  static let margin: CGFloat = 24

  private var listening = false
  private var voice: Double = 0
  private var volume: Double = 0
  private var energy: Double = 0
  private var processing: Double = 0

  private var pulse: Double = 0
  private var orbit: Double = 0
  private var priorTick: Double?
  private var started: Double?
  private var paused: Double?
  private var processingSince: Double?

  var sheenEpoch: Double? {
    processingSince
  }

  var wantsLight: Bool {
    listening || processingSince != nil
  }

  var isIdle: Bool {
    !wantsLight && energy < 0.005
  }

  mutating func update(_ state: ComposerState, at time: Double) {
    let recording = state.phase == .recording && state.mode != .audioOnly
    if recording != listening {
      listening = recording
      if recording {
        started = time
        paused = nil
        orbit = 0
      } else if state.showsPlayer {
        paused = time
      }
    }

    voice = recording ? Double(state.voice?.loudness ?? 0) : 0

    if state.phase == .enhancing {
      if processingSince == nil {
        processingSince = time
        paused = nil
      }
    } else {
      processingSince = nil
    }

    if state.phase == .idle || state.mode == .audioOnly || state.phase == .submitting {
      clear()
    }
  }

  mutating func clear() {
    energy = 0
    volume = 0
    processing = 0
    priorTick = nil
    started = nil
    paused = nil
  }

  mutating func advance(to time: Double) {
    let delta = min(0.1, max(0, time - (priorTick ?? time - 1.0 / 60)))
    priorTick = time

    volume = approach(volume, toward: voice, rate: voice > volume ? 14 : 3.5, delta: delta)
    energy = approach(energy, toward: wantsLight ? 1 : 0, rate: wantsLight ? 8 : 3.8, delta: delta)
    processing = approach(processing, toward: processingSince == nil ? 0 : 1, rate: 5, delta: delta)

    pulse += delta
    orbit += delta * (1 + 0.6 * volume + 1.8 * processing)
  }

  func frame(
    at time: Double,
    size: CGSize,
    radius: CGFloat,
    palette: GlowTones,
    reduced: Bool
  ) -> GlowFrame {
    let rect = CGRect(origin: .zero, size: size).insetBy(dx: Self.margin, dy: Self.margin)
    let edge = Perimeter(rect: rect, radius: radius)

    let elapsed = reduced ? 2 : max(0, time - (started ?? time - 2))
    let angle = reduced ? 2 : orbit
    let flicker = 1 + 0.2 * processing * sin(7 * pulse)
    let brightness = reduced ? 0.6 : (0.73 + 0.68 * volume) * flicker
    let wave = listening && !reduced ? min(1, elapsed / 0.85) : 1

    let timeInSweep = max(0, time - (processingSince ?? paused ?? time))
    let passes = ContourSheen.fronts(
      width: rect.width,
      time: timeInSweep,
      once: processingSince == nil
    )

    let rest = paused == nil ? 0 : 0.35
    let sweep = processingSince == nil ? rest : processing

    return GlowFrame(
      field: SIMD4(Float(size.width), Float(size.height), Float(edge.radius), Float(Self.margin)),
      dynamics: SIMD4(
        Float(pulse),
        Float(volume),
        reduced ? 0.84 : Float(energy),
        Float(processing)
      ),
      effect: SIMD4(Float(wave), Float(timeInSweep), Float(sweep), reduced ? 1 : 0),
      azure: edge.light(.azure, elapsed: elapsed, orbit: angle, power: brightness),
      violet: edge.light(.violet, elapsed: elapsed, orbit: angle, power: brightness),
      ice: edge.light(.ice, elapsed: elapsed, orbit: angle, power: brightness),
      front: passes.0.vector,
      echo: passes.1.vector,
      palette: palette
    )
  }
}

// MARK: - Response

extension GlowEnvelope {
  private func approach(
    _ value: Double,
    toward target: Double,
    rate: Double,
    delta: Double
  ) -> Double {
    target + (value - target) * exp(-delta * rate)
  }
}

/// The first two lights launch from the bottom. A softer one joins at the far side.
private struct Perimeter {
  let rect: CGRect
  let radius: CGFloat

  init(rect: CGRect, radius: CGFloat) {
    self.rect = rect
    self.radius = max(0.01, min(radius, rect.width * 0.5, rect.height * 0.5))
  }

  struct Light {
    let delay: Double
    let duration: Double
    let origin: Double
    let launchDistance: Double
    let direction: Double
    let period: Double
    let reach: Float
    let intensity: Double

    static let azure = Light(
      delay: 0,
      duration: 1,
      origin: 0,
      launchDistance: 0.5,
      direction: 1,
      period: 8.6,
      reach: 36,
      intensity: 1
    )
    static let violet = Light(
      delay: 0.05,
      duration: 1.1,
      origin: 0,
      launchDistance: 0.5,
      direction: -1,
      period: 7.4,
      reach: 34,
      intensity: 0.9
    )
    static let ice = Light(
      delay: 0.9,
      duration: 1.2,
      origin: 0.5,
      launchDistance: 0.08,
      direction: -1,
      period: 13,
      reach: 52,
      intensity: 0.7
    )
  }

  func light(_ light: Light, elapsed: Double, orbit: Double, power: Double) -> SIMD4<Float> {
    let running = max(0, elapsed - light.delay)
    let launch = min(1, running / light.duration)
    let eased = 1 - pow(1 - launch, 2.6)

    let offset = light.origin + light.launchDistance * eased
    let drift = max(0, orbit - light.duration - light.delay) / light.period
    let point = position(at: (offset + drift) * light.direction)

    let strength = power * light.intensity * min(1, running / 0.18)

    return SIMD4(Float(point.x), Float(point.y), Float(strength), light.reach)
  }

  // Fold a lap into a quarter: horizontal, quarter-circle, vertical.
  private func position(at lap: Double) -> CGPoint {
    let portion = (lap - floor(lap)) * 4
    let quarter = Int(portion)
    let along = portion - Double(quarter)

    let xAxis = rect.width * 0.5 - radius
    let yAxis = rect.height * 0.5 - radius
    let quarterTurn = CGFloat.pi * 0.5 * radius
    let distance = (quarter.isMultiple(of: 2) ? along : 1 - along) * (xAxis + quarterTurn + yAxis)

    let radians = min(.pi * 0.5, max(0, (distance - xAxis) / radius))
    let horizontal = min(distance, xAxis) + radius * sin(radians)
    let vertical = yAxis + radius * cos(radians) - max(0, distance - xAxis - quarterTurn)

    return CGPoint(
      x: rect.midX + (quarter < 2 ? -horizontal : horizontal),
      y: rect.midY + (quarter == 0 || quarter == 3 ? vertical : -vertical)
    )
  }
}
