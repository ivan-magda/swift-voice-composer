import CoreGraphics
import Foundation
import QuartzCore

/// A recording has one time scale from its first syllable. New bars enter at the right edge,
/// older ones travel left at a constant speed, whatever the input's buffer size is.
@MainActor
final class LiveWaveform {
  static let pitch: CGFloat = 3.6
  static let barWidth: CGFloat = 2.25
  static let secondsPerBar = 0.09

  let layer = CALayer()
  /// The tallest bar relative to the iOS timeline.
  private let scale: CGFloat
  private let paint = CAGradientLayer()
  private let bars = CALayer()
  private let strip = CAShapeLayer()
  private let rest = CAShapeLayer()
  private let fade = CAGradientLayer()
  private var history = LevelHistory()
  private var size = CGSize.zero
  private var isMoving = false

  init(scale: CGFloat = 1) {
    self.scale = scale

    fade.startPoint = CGPoint(x: 0, y: 0.5)
    fade.endPoint = CGPoint(x: 1, y: 0.5)
    fade.colors = [0, 1, 1, 0].map { CGColor(gray: 0, alpha: $0) }
    layer.mask = fade

    strip.anchorPoint = .zero
    rest.anchorPoint = .zero
    rest.opacity = 0.34

    bars.addSublayer(rest)
    bars.addSublayer(strip)

    // The colors stay in place while the bars travel through them.
    paint.startPoint = CGPoint(x: 0, y: 0.5)
    paint.endPoint = CGPoint(x: 1, y: 0.5)
    paint.mask = bars
    layer.addSublayer(paint)
  }

  func begin(with levels: [Float], duration: TimeInterval) {
    history = LevelHistory(levels: levels, duration: duration, step: Self.secondsPerBar)
    isMoving = false
    strip.removeAllAnimations()
    rest.removeAllAnimations()
  }

  func append(_ level: Float, at duration: TimeInterval) {
    history.append(level, at: duration)
  }

  func layout(in bounds: CGRect, colors: [CGColor], animated: Bool) {
    guard bounds.width > 1, bounds.height > 1 else {
      return
    }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    layer.frame = bounds
    if size != bounds.size {
      size = bounds.size
      fade.frame = CGRect(origin: .zero, size: size)
      paint.frame = fade.frame
      bars.frame = fade.frame

      let edge = NSNumber(value: Double(min(0.5, 18 / size.width)))
      let entry = NSNumber(value: Double(max(0.5, 1 - 7 / size.width)))
      fade.locations = [0, edge, entry, 1]
    }

    paint.colors = colors
    draw()
    advance(animated: animated)
  }
}

// MARK: - Drawing

extension LiveWaveform {
  private var head: CGFloat {
    CGFloat(history.duration / Self.secondsPerBar) * Self.pitch
  }

  private func barHeight(for level: CGFloat) -> CGFloat {
    max(Self.barWidth, scale * Waveform.height(for: level))
  }

  private func draw() {
    // Keep one spare column at each end so an animated step never uncovers a gap.
    let first = Int(((head - size.width) / Self.pitch).rounded(.down)) - 2
    let voiced = CGMutablePath()
    let quiet = CGMutablePath()

    for column in first..<history.peaks.count {
      let height = column < 0 ? Self.barWidth : barHeight(for: history.peaks[column])
      let bar = CGRect(
        x: CGFloat(column) * Self.pitch,
        y: (size.height - height) / 2,
        width: Self.barWidth,
        height: height
      )
      let path = column < 0 ? quiet : voiced
      path.addRoundedRect(
        in: bar,
        cornerWidth: Self.barWidth / 2,
        cornerHeight: Self.barWidth / 2
      )
    }

    strip.path = voiced
    rest.path = quiet
  }

  private func advance(animated: Bool) {
    let target = CGPoint(x: size.width - head, y: 0)
    guard strip.position != target else {
      // New words also lay out the track. Only new audio sets the pace.
      return
    }

    // Readings of one packet arrive in a burst. The distance sets the pace, not their arrival.
    let current = strip.presentation()?.position.x ?? strip.position.x
    let interval = min(0.2, abs(current - target.x) / Self.pitch * Self.secondsPerBar)
    let continues = animated && isMoving
    isMoving = true

    for shape in [strip, rest] {
      shape.position = target
      guard continues else {
        continue
      }

      let scroll = CABasicAnimation(keyPath: "position.x")
      scroll.fromValue = current
      scroll.toValue = target.x
      scroll.duration = interval
      shape.add(scroll, forKey: "scroll")
    }
  }
}

/// Peaks in equal slices of time. A slice that has already scrolled away never changes.
struct LevelHistory {
  private(set) var peaks: [CGFloat] = []
  private(set) var duration: TimeInterval = 0
  private let step: TimeInterval

  init(levels: [Float] = [], duration: TimeInterval = 0, step: TimeInterval = 0.09) {
    self.step = step
    guard !levels.isEmpty, duration > 0 else {
      return
    }

    // Earlier takes arrive without timestamps. Spread them over their known length.
    for (index, level) in levels.enumerated() {
      append(level, at: duration * Double(index + 1) / Double(levels.count))
    }
  }

  mutating func append(_ level: Float, at time: TimeInterval) {
    guard time > duration else {
      return
    }

    duration = time
    let slice = Int(((time / step) - 0.000_001).rounded(.down))
    while peaks.count <= slice {
      peaks.append(CGFloat(level))
    }

    peaks[slice] = max(peaks[slice], CGFloat(level))
  }
}
