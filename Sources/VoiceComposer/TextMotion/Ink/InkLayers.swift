import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@MainActor
enum InkLayers {
  static func place(_ layer: CALayer, above field: CALayer, in host: CALayer) {
    layer.anchorPoint = .zero
    layer.position = field.frame.origin
    layer.bounds = field.bounds
    layer.masksToBounds = true
    host.addSublayer(layer)

    #if os(macOS)
      guard let visible = field.presentation()?.bounds.height,
        visible > 0, visible + 1 < field.bounds.height
      else {
        return
      }

      // A new line can arrive before the card's lower edge has reached its target.
      let opening = CABasicAnimation(keyPath: "bounds.size.height")
      opening.fromValue = visible
      opening.toValue = field.bounds.height
      opening.duration = 0.33
      opening.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.2, 0.15, 1)
      layer.add(opening, forKey: "reflow")
    #endif
  }

  static func word(
    _ bitmap: InkBitmap,
    born: TimeInterval,
    ink: CGColor,
    tint: CGColor,
    in parent: CALayer
  ) {
    let word = CALayer()
    word.frame = bitmap.frame
    word.backgroundColor = ink
    parent.addSublayer(word)

    word.mask = focus(bitmap, reversed: false, at: born)

    let start = word.convertTime(born, from: nil)

    if born + WordReveal.focus > CACurrentMediaTime() {
      glint(in: word, start: start)
    }

    let color = CAKeyframeAnimation(keyPath: "backgroundColor")
    color.values = [tint, tint, ink]
    color.keyTimes = [0, 0.35, 1]
    color.duration = WordReveal.focus + WordReveal.cooling
    color.beginTime = start
    color.fillMode = .backwards
    word.add(color, forKey: "cool")

    arrive(word, at: start)
  }

  /// Color glyphs have no single ink to warm up, so they only come into focus.
  static func picture(_ bitmap: InkBitmap, born: TimeInterval, in parent: CALayer) {
    let picture = CALayer()
    picture.frame = bitmap.frame
    parent.addSublayer(picture)
    picture.addSublayer(focus(bitmap, reversed: false, at: born))
    arrive(picture, at: picture.convertTime(born, from: nil))
  }

  static func dissolve(_ image: InkBitmap, in parent: CALayer, at time: TimeInterval) {
    let old = CALayer()
    old.frame = image.frame
    old.opacity = 0
    parent.addSublayer(old)
    old.addSublayer(focus(image, reversed: true, at: time))

    let dissolve = CABasicAnimation(keyPath: "opacity")
    dissolve.fromValue = 1
    dissolve.toValue = 0

    let rise = CABasicAnimation(keyPath: "position.y")
    rise.fromValue = old.position.y
    rise.toValue = old.position.y - 6

    let group = CAAnimationGroup()
    group.animations = [rise, dissolve]
    group.duration = WordReveal.dissolve
    group.beginTime = old.convertTime(time, from: nil)
    group.fillMode = .backwards
    old.add(group, forKey: "dissolve")
  }

  /// Dims words that may still change.
  static func fade(_ rects: [CGRect], in backing: CALayer) -> CAShapeLayer? {
    guard !rects.isEmpty else {
      return nil
    }

    let mask = cutout(of: rects, in: backing.bounds)
    mask.backgroundColor = CGColor(gray: 0, alpha: 0.58)
    backing.mask = mask
    return mask
  }

  /// Hides parts of the real text while their animated copies are on screen.
  static func cutout(
    of rects: [CGRect],
    in bounds: CGRect,
    visible: CGRect? = nil
  ) -> CAShapeLayer {
    let holes = CGMutablePath()
    for rect in rects {
      holes.addRect(rect)
    }

    let mask = CAShapeLayer()
    mask.frame = bounds
    mask.bounds = bounds
    // Boxes of neighboring lines overlap, so an even-odd fill would show the words again there.
    mask.path = CGPath(rect: visible ?? bounds, transform: nil).subtracting(holes)
    return mask
  }

  static func caret(
    _ frame: CGRect,
    in parent: CALayer,
    tint: CGColor,
    start: TimeInterval,
    delay: TimeInterval
  ) {
    let caret = CALayer()
    caret.frame = frame
    caret.cornerRadius = 1
    caret.backgroundColor = tint
    parent.addSublayer(caret)

    let blink = CAKeyframeAnimation(keyPath: "opacity")
    blink.values = [1, 1, 0, 0, 1]
    blink.keyTimes = [0, 0.42, 0.5, 0.92, 1]
    blink.duration = 1
    blink.beginTime = caret.convertTime(start + 0.5, from: nil)
    blink.repeatCount = .infinity
    caret.add(blink, forKey: "blink")

    guard delay > 0 else {
      return
    }

    let entrance = CABasicAnimation(keyPath: "opacity")
    entrance.fromValue = 0
    entrance.toValue = 1
    entrance.beginTime = caret.convertTime(start + delay, from: nil)
    entrance.duration = 0.1
    entrance.fillMode = .backwards
    caret.add(entrance, forKey: "entrance")
  }
}

// MARK: - Focus

extension InkLayers {
  private static func glint(in word: CALayer, start: CFTimeInterval) {
    let beam = CAGradientLayer()
    let clear = CGColor(gray: 1, alpha: 0)

    beam.colors = [clear, CGColor(gray: 1, alpha: 0.58), clear]
    beam.startPoint = CGPoint(x: 0, y: 0.5)
    beam.endPoint = CGPoint(x: 1, y: 0.5)
    beam.bounds = CGRect(x: 0, y: 0, width: 18, height: word.bounds.height)
    beam.position = CGPoint(x: word.bounds.width + 10, y: word.bounds.midY)
    word.addSublayer(beam)

    let flash = CABasicAnimation(keyPath: "position.x")
    flash.fromValue = -10
    flash.toValue = beam.position.x
    flash.beginTime = start + 0.045
    flash.duration = 0.25
    flash.fillMode = .backwards
    beam.add(flash, forKey: "glint")
  }

  private static func arrive(_ word: CALayer, at start: CFTimeInterval) {
    let motion = CABasicAnimation(keyPath: "transform")
    var displacement = CATransform3DMakeTranslation(0, 3, 0)
    displacement = CATransform3DScale(displacement, 0.96, 0.96, 1)

    motion.fromValue = displacement
    motion.toValue = CATransform3DIdentity
    motion.duration = WordReveal.focus
    motion.beginTime = start
    motion.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
    motion.fillMode = .backwards
    word.add(motion, forKey: "lift")

    let fade = CABasicAnimation(keyPath: "opacity")
    fade.fromValue = 0
    fade.toValue = 1
    fade.beginTime = start
    fade.duration = 0.11
    fade.fillMode = .backwards
    word.add(fade, forKey: "appear")
  }

  private static func focus(_ bitmap: InkBitmap, reversed: Bool, at time: TimeInterval) -> CALayer {
    let layer = CALayer()
    layer.frame = CGRect(origin: .zero, size: bitmap.frame.size)
    layer.contentsScale = bitmap.scale
    layer.contents = bitmap.image

    let duration = reversed ? WordReveal.dissolve : WordReveal.focus
    guard time + duration > CACurrentMediaTime() else {
      return layer
    }

    let frames = bitmap.focusSteps()
    let focus = CAKeyframeAnimation(keyPath: "contents")
    focus.values = reversed ? Array(frames.reversed()) : frames
    focus.calculationMode = .discrete
    focus.duration = duration
    focus.beginTime = layer.convertTime(time, from: nil)
    focus.fillMode = .backwards
    layer.add(focus, forKey: "focus")
    return layer
  }
}
