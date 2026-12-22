import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

/// A transparent, non-interactive surface underneath the text. Its parent owns all geometry.
@MainActor
final class VoiceGlowView: MotionView {
  static let margin = GlowEnvelope.margin
  var radius: CGFloat = 23
  var sheenEpoch: CFTimeInterval? { envelope.sheenEpoch }

  private var envelope = GlowEnvelope()
  private var palette: GlowPalette?
  private var pipeline: GlowPipeline?
  private var hasRequestedPipeline = false
  private var renderer: GlowRenderer?
  private var fallback: GlowFallback?
  private let clock = ComposerDisplayLink()

  override init(frame: CGRect) {
    super.init(frame: frame)
    #if os(macOS)
      wantsLayer = true
      setAccessibilityElement(false)
    #else
      isOpaque = false
      isUserInteractionEnabled = false
      accessibilityElementsHidden = true
    #endif
    observeEnvironment()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("Use init(frame:)")
  }

  func update(_ state: ComposerState) {
    let wasActive = envelope.wantsLight
    envelope.update(state, at: CACurrentMediaTime())
    if state.mode != .audioOnly && (state.phase == .preparing || envelope.wantsLight) {
      prewarm()
    }

    if wasActive != envelope.wantsLight || !clock.isRunning || envelope.isIdle {
      synchronize()
    }
  }

  #if os(macOS)
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      environmentChanged()
    }

    override func viewDidHide() {
      super.viewDidHide()
      suspend()
    }

    override func viewDidUnhide() {
      super.viewDidUnhide()
      synchronize()
    }

    override func viewDidChangeEffectiveAppearance() {
      super.viewDidChangeEffectiveAppearance()
      environmentChanged()
    }

    override func layout() {
      super.layout()
      synchronize()
    }
  #else
    override func didMoveToWindow() {
      super.didMoveToWindow()
      environmentChanged()
    }

    override func tintColorDidChange() {
      super.tintColorDidChange()
      environmentChanged()
    }

    override func layoutSubviews() {
      super.layoutSubviews()
      synchronize()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
      super.traitCollectionDidChange(previousTraitCollection)
      environmentChanged()
    }
  #endif
}

// MARK: - Clock and surfaces

extension VoiceGlowView {
  private func prewarm() {
    guard !hasRequestedPipeline && !motionReduced else {
      return
    }

    hasRequestedPipeline = true
    Task { [weak self] in
      let pipeline = await GlowPipeline.shared.value
      self?.pipeline = pipeline
    }
  }

  private func synchronize() {
    guard !envelope.isIdle && visible else {
      suspend()
      return
    }

    if motionReduced {
      clock.stop()
      if envelope.wantsLight {
        render(at: CACurrentMediaTime(), reduced: true)
      } else {
        suspend()
      }
      return
    }

    if !clock.isRunning {
      let rate: Float = ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
      clock.start(in: self, framesPerSecond: rate) { [weak self] timestamp in
        self?.tick(timestamp)
      }
    }
  }

  private func tick(_ timestamp: CFTimeInterval) {
    guard visible else {
      suspend()
      return
    }

    envelope.advance(to: timestamp)
    if envelope.isIdle {
      suspend()
      return
    }

    render(at: timestamp, reduced: false)
  }

  private func suspend() {
    clock.stop()
    renderer?.surface.removeFromSuperlayer()
    renderer = nil
    fallback?.surface.removeFromSuperlayer()
    fallback = nil
    if !envelope.wantsLight {
      envelope.clear()
    }
  }

  private func render(at timestamp: CFTimeInterval, reduced: Bool) {
    #if os(macOS)
      guard let layer else { return }
    #endif
    let size = layer.presentation()?.bounds.size ?? bounds.size
    guard min(size.width, size.height) > GlowEnvelope.margin * 2 else {
      return
    }

    if palette == nil {
      palette = colors()
    }
    guard let palette else {
      return
    }

    let frame = envelope.frame(
      at: timestamp,
      size: size,
      radius: radius,
      palette: palette,
      reduced: reduced
    )
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    if let pipeline, !reduced {
      if renderer == nil {
        let renderer = GlowRenderer(pipeline: pipeline)
        layer.addSublayer(renderer.surface)
        self.renderer = renderer
      }
      if renderer?.draw(frame, target: bounds.size, scale: renderScale) == true {
        fallback?.surface.removeFromSuperlayer()
        fallback = nil
        return
      }
    }

    renderer?.surface.removeFromSuperlayer()
    renderer = nil
    if fallback == nil {
      let fallback = GlowFallback()
      layer.addSublayer(fallback.surface)
      self.fallback = fallback
    }

    fallback?.draw(frame)
  }
}

// MARK: - Environment

extension VoiceGlowView {
  private var renderScale: CGFloat {
    #if os(macOS)
      window?.backingScaleFactor ?? 2
    #else
      min(2.5, max(1, traitCollection.displayScale))
    #endif
  }

  private var visible: Bool {
    guard let window, !window.isHiddenForGlow,
      min(bounds.width, bounds.height) > GlowEnvelope.margin * 2
    else {
      return false
    }

    #if os(macOS)
      return !isHiddenOrHasHiddenAncestor && !visibleRect.isEmpty
    #else
      var current: UIView? = self
      while let view = current {
        if view.isHidden || view.alpha < 0.01 { return false }
        current = view.superview
      }
      return window.bounds.intersects(convert(bounds, to: window))
    #endif
  }

  private var motionReduced: Bool {
    #if os(macOS)
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    #else
      UIAccessibility.isReduceMotionEnabled
    #endif
  }

  private func colors() -> GlowPalette {
    #if os(macOS)
      var accent = NSColor.controlAccentColor
      effectiveAppearance.performAsCurrentDrawingAppearance {
        accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
      }
      return GlowPalette(
        accent: accent,
        dark: effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
        highContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
      )
    #else
      GlowPalette(
        accent: tintColor.resolvedColor(with: traitCollection),
        dark: traitCollection.userInterfaceStyle == .dark,
        highContrast: traitCollection.accessibilityContrast == .high
      )
    #endif
  }

  private func observeEnvironment() {
    #if os(macOS)
      observe(NSWindow.didChangeOcclusionStateNotification)
      observe(NSApplication.didBecomeActiveNotification)
      observe(NSApplication.didResignActiveNotification)
      observe(
        NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
        in: NSWorkspace.shared.notificationCenter
      )
    #else
      observe(UIScene.didActivateNotification)
      observe(UIScene.willDeactivateNotification)
      observe(UIScene.didEnterBackgroundNotification)
      observe(UIAccessibility.reduceMotionStatusDidChangeNotification)
    #endif
    observe(.NSProcessInfoPowerStateDidChange)
  }

  private func observe(_ name: Notification.Name, in center: NotificationCenter = .default) {
    center.addObserver(self, selector: #selector(displayChanged(_:)), name: name, object: nil)
  }

  @objc nonisolated private func displayChanged(_ notification: Notification) {
    Task { @MainActor [weak self] in self?.environmentChanged() }
  }

  private func environmentChanged() {
    palette = nil
    clock.stop()
    synchronize()
  }
}

#if os(macOS)
  extension NSWindow {
    fileprivate var isHiddenForGlow: Bool {
      !occlusionState.contains(.visible) || !isVisible || isMiniaturized
    }
  }
#else
  extension UIWindow {
    fileprivate var isHiddenForGlow: Bool {
      isHidden || windowScene?.activationState != .foregroundActive
    }
  }
#endif
