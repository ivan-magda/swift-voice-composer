import Foundation
import QuartzCore

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@MainActor
final class TranscriptMotion {
  weak var field: TranscriptField?
  var listening = false {
    didSet {
      if listening != oldValue {
        requestLayout()
      }
    }
  }
  var processingSince: CFTimeInterval? {
    didSet {
      if processingSince != oldValue {
        sweepEpoch = nil
        requestLayout()
      }
    }
  }

  private var plan = WordReveal()
  private var sweepEpoch: CFTimeInterval?
  private var lastUpdate: CFTimeInterval = 0
  private var departure: (image: InkBitmap, time: TimeInterval)?
  private var suggestionID: UUID?
  private var completion: (() -> Void)?
  private var settle: Task<Void, Never>?
  private var sweepEnd: Task<Void, Never>?
  private var overlay: CALayer?
  private var drawnViewport: CGRect?
  private var cutout: CAShapeLayer?
  private var readiness: Task<Void, Never>?
  private var onVisible: (() -> Void)?

  private var transcript = false
  private var provisional = false

  init(_ field: TranscriptField) {
    self.field = field
  }

  func delayEntrance() {
    plan.notBefore = CACurrentMediaTime() + 0.31
  }

  func pauseSweep() {
    guard let field, field.animatesInk, !field.plainText.isEmpty else {
      return
    }

    sweepEpoch = CACurrentMediaTime()
    sweepEnd?.cancel()
    sweepEnd = Task { [weak self] in
      try? await Task.sleep(for: .seconds(ContourSheen.onceDuration))
      guard !Task.isCancelled else {
        return
      }
      self?.sweepEpoch = nil
      self?.requestLayout()
    }
    requestLayout()
  }

  func showTranscript(_ words: String, provisional: Bool) {
    guard let field else {
      return
    }

    let previous = field.plainText
    guard !transcript || words != previous || provisional != self.provisional else {
      return
    }

    let restoringOriginal = !transcript && !listening && !provisional
    if !transcript {
      let entrance = plan.notBefore
      cancel()
      plan.notBefore = entrance
    }
    readiness?.cancel()
    readiness = nil
    onVisible = nil
    transcript = true
    self.provisional = provisional
    lastUpdate = CACurrentMediaTime()
    if !restoringOriginal {
      plan.transcribe(words, replacing: previous, provisional: provisional, at: lastUpdate)
    }
    clearOverlay()
    field.replaceValue(words)
    scheduleSettlement()
    requestLayout()
  }

  func showEditor(_ value: String) {
    guard let field else {
      return
    }

    if transcript || suggestionID != nil || field.plainText != value {
      cancel()
      field.replaceValue(value)
      requestLayout()
    }
  }

  func showSuggestion(_ suggestion: Suggestion, completion: @escaping () -> Void) {
    guard let field, suggestionID != suggestion.id else {
      return
    }

    let now = CACurrentMediaTime()
    let departureStart = max(now, (processingSince ?? now - 1) + 0.48)
    let old = field.animatesInk ? TextGeometry(field)?.bitmap() : nil
    cancel()
    if let old {
      departure = (old, departureStart)
    }

    suggestionID = suggestion.id
    self.completion = completion
    field.replaceValue(suggestion.text)
    field.hideInsertionPoint(true)
    plan.rewrite(suggestion.text, at: departureStart + 0.16)

    guard field.animatesInk, !plan.arrivals.isEmpty else {
      finishSuggestion()
      return
    }

    scheduleSettlement()
    requestLayout()
  }

  func whenVisible(_ action: @escaping () -> Void) {
    if readiness != nil {
      onVisible = action
      return
    }

    guard field?.animatesInk == true, let last = plan.readableAt else {
      action()
      return
    }

    let delay = last - CACurrentMediaTime()
    guard delay > 0 else {
      action()
      return
    }

    onVisible = action
    readiness = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled, let self else {
        return
      }
      let notify = onVisible
      onVisible = nil
      readiness = nil
      notify?()
    }
  }

  func finishSuggestion() {
    guard let completion else {
      return
    }

    cancel()
    completion()
  }

  func cancel() {
    readiness?.cancel()
    readiness = nil
    onVisible = nil
    settle?.cancel()
    settle = nil
    sweepEnd?.cancel()
    sweepEnd = nil
    sweepEpoch = nil
    completion = nil
    suggestionID = nil
    departure = nil
    transcript = false
    plan = WordReveal()
    clearOverlay()
    field?.hideInsertionPoint(false)
  }
}

// MARK: - Layout and handover

extension TranscriptMotion {
  func updateGeometry() {
    guard let field, field.animatesInk, !field.plainText.isEmpty else {
      clearOverlay()
      return
    }

    guard let backing = field.inkLayer, let destination = backing.superlayer,
      let geometry = TextGeometry(field), geometry.viewport != drawnViewport
    else {
      return
    }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    clearOverlay()
    drawnViewport = geometry.viewport
    guard transcript || suggestionID != nil || processingSince != nil else {
      return
    }

    let parent = CALayer()
    parent.zPosition = 2
    InkLayers.place(parent, above: backing, in: destination)
    overlay = parent

    let palette = geometry.palette()
    if let departure, departure.time + WordReveal.dissolve > CACurrentMediaTime() {
      InkLayers.dissolve(departure.image, in: parent, ink: palette.ink, at: departure.time)
    }

    let sweep = suggestionID == nil ? processingSince ?? sweepEpoch : nil
    if !plan.arrivals.isEmpty || sweep != nil, let bitmap = geometry.bitmap() {
      paintWords(in: parent, geometry: geometry, bitmap: bitmap)
      if let sweep {
        InkSheen.add(
          bitmap,
          geometry: geometry,
          in: parent,
          start: sweep,
          once: processingSince == nil
        )
      }
    }

    if plan.arrivals.isEmpty, let range = plan.provisionalRange,
      let word = geometry.textRange(range)
    {
      fadeProvisional(geometry.rectangles(for: word), in: backing)
    }

    if listening && transcript, let caret = geometry.caret(), caret.intersects(geometry.viewport) {
      InkLayers.caret(caret, in: parent, tint: palette.tint, start: lastUpdate)
    }
  }

  private func clearOverlay() {
    guard overlay != nil else {
      return
    }
    overlay?.removeFromSuperlayer()
    overlay = nil
    drawnViewport = nil
    if let cutout, field?.inkLayer?.mask === cutout {
      field?.inkLayer?.mask = nil
    }
    cutout = nil
  }

  func refreshAppearance() {
    if field?.animatesInk == false {
      clearOverlay()
    }
    requestLayout()
  }

  private func requestLayout() {
    drawnViewport = nil
    field?.scheduleLayout()
  }

  private func scheduleSettlement() {
    settle?.cancel()
    guard field?.animatesInk == true, let end = plan.end else {
      return
    }

    let delay = max(0, end - CACurrentMediaTime())
    settle = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled, let self else {
        return
      }

      if completion != nil {
        finishSuggestion()
      } else {
        plan.settle()
        requestLayout()
      }
    }
  }
}

// MARK: - Word masks

extension TranscriptMotion {
  private func fadeProvisional(_ rects: [CGRect], in backing: CALayer) {
    guard !rects.isEmpty else {
      return
    }

    let path = CGMutablePath()
    path.addRect(backing.bounds)
    for rect in rects {
      path.addRect(rect)
    }

    let mask = CAShapeLayer()
    mask.frame = backing.bounds
    mask.bounds = backing.bounds
    mask.path = path
    mask.fillRule = .evenOdd
    mask.backgroundColor = CGColor(gray: 0, alpha: 0.58)
    backing.mask = mask
    cutout = mask
  }

  private func paintWords(
    in parent: CALayer,
    geometry: TextGeometry,
    bitmap: InkBitmap
  ) {
    let now = CACurrentMediaTime()
    let palette = geometry.palette()
    let path = CGMutablePath()
    path.addRect(geometry.viewport)
    var covered = false
    for arrival in plan.arrivals {
      let range = arrival.range
      guard arrival.birth + WordReveal.focus + WordReveal.cooling > now,
        let textRange = geometry.textRange(range)
      else {
        continue
      }

      let rects = geometry.rectangles(for: textRange)
      for rect in rects {
        guard let word = bitmap.crop(to: rect) else {
          continue
        }

        let ink = range == plan.provisionalRange ? palette.provisional : palette.ink
        let place = word.frame.midX / max(1, geometry.viewport.width)
        let tint = palette.light.ink(across: place)
        InkLayers.word(word, born: arrival.birth, ink: ink, tint: tint, in: parent)
        path.addRect(word.frame)
        covered = true
      }
    }

    guard covered, let field else {
      return
    }

    let mask = CAShapeLayer()
    mask.frame = field.bounds
    mask.bounds = field.bounds
    mask.path = path
    mask.fillRule = .evenOdd
    field.inkLayer?.mask = mask
    cutout = mask
  }
}
