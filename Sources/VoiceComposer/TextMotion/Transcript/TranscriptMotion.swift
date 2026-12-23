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
  private var departure: InkDeparture?
  private var suggestionID: UUID?
  private var completion: (() -> Void)?
  /// Accepted words whose color has not settled yet.
  private var cooling: String?
  private var settle: Task<Void, Never>?
  private var sweepEnd: Task<Void, Never>?
  private var overlay: CALayer?
  private var drawnViewport: CGRect?
  private var cutout: CAShapeLayer?
  private var caretLine: CGFloat?
  private var wrappedAt: CFTimeInterval?
  private var readiness: Task<Void, Never>?
  private var onVisible: (() -> Void)?

  private var transcript = false
  private var provisional = false

  init(_ field: TranscriptField) {
    self.field = field
  }

  func delayEntrance() {
    plan.notBefore = CACurrentMediaTime() + 0.5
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
    let improved = restoringOriginal && words != previous

    let now = CACurrentMediaTime()
    let old = improved ? InkDeparture(field, revealing: plan, at: now) : nil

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
    lastUpdate = now
    if let old {
      departure = old
      plan.refocus(words, at: lastUpdate + 0.12)
    } else if !restoringOriginal {
      if previous.isEmpty && !words.isEmpty && now >= plan.notBefore {
        departure = InkDeparture(placeholderOf: field, at: now)
      }
      plan.transcribe(words, replacing: previous, provisional: provisional, at: lastUpdate)
    }
    clearOverlay()
    field.replaceValue(words)
    scheduleSettlement()
    requestLayout()
  }

  /// Earlier text comes back softly after an improvement is undone or cancelled.
  func showEditor(_ value: String, returning: Bool) {
    guard let field else {
      return
    }

    let stale = cooling != nil && cooling != value
    guard transcript || suggestionID != nil || stale || field.plainText != value else {
      return
    }

    let now = CACurrentMediaTime()
    let replaces = !value.isEmpty && field.plainText != value
    let returns = replaces && (returning || suggestionID != nil)
    let old = returns ? InkDeparture(field, revealing: plan, at: now) : nil

    cancel()
    field.replaceValue(value)

    if let old {
      departure = old
      cooling = value
      plan.refocus(value, at: now + 0.12)
      scheduleSettlement()
    }

    requestLayout()
  }

  func showSuggestion(_ suggestion: Suggestion, completion: @escaping () -> Void) {
    guard let field, suggestionID != suggestion.id else {
      return
    }

    let now = CACurrentMediaTime()
    let departureStart = max(now, (processingSince ?? now - 1) + 0.48)
    let old = InkDeparture(field, revealing: plan, at: departureStart)
    cancel()
    departure = old

    suggestionID = suggestion.id
    self.completion = completion
    field.replaceValue(suggestion.text)
    field.showBeginning()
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
      if cooling != nil {
        cancel()
      }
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
    cooling = nil
    departure = nil
    transcript = false
    plan = WordReveal()
    clearOverlay()
    field?.hideInsertionPoint(false)
  }
}

// MARK: - Suggestion

extension TranscriptMotion {
  /// The words can be read, so the panel returns to work while their color cools.
  private func concludeSuggestion() {
    let notify = completion
    completion = nil
    suggestionID = nil
    cooling = field?.plainText
    field?.hideInsertionPoint(false)
    scheduleSettlement()
    requestLayout()
    notify?()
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
    guard transcript || suggestionID != nil || cooling != nil || processingSince != nil else {
      return
    }

    let parent = CALayer()
    parent.zPosition = 2
    InkLayers.place(parent, above: backing, in: destination)
    overlay = parent

    let palette = geometry.palette()
    departure?.draw(in: parent, over: geometry.viewport)

    let sweep = suggestionID == nil ? processingSince ?? sweepEpoch : nil
    paintWords(in: parent, geometry: geometry)
    if let sweep, let bitmap = geometry.bitmap() {
      InkSheen.add(
        bitmap.erasing(geometry.colorGlyphs(in: field.plainText)),
        geometry: geometry,
        in: parent,
        start: sweep,
        once: processingSince == nil
      )
    }

    if plan.arrivals.isEmpty, let range = plan.provisionalRange,
      let word = geometry.textRange(range)
    {
      cutout = InkLayers.fade(geometry.rectangles(for: word), in: backing)
    }

    if listening && transcript, let caret = geometry.caret(), caret.intersects(geometry.viewport) {
      paintCaret(caret, in: parent, tint: palette.tint)
    }
  }

  private func paintCaret(_ caret: CGRect, in parent: CALayer, tint: CGColor) {
    if let caretLine, caret.minY > caretLine + 1 {
      wrappedAt = lastUpdate
    }
    caretLine = caret.minY

    // The card opens a new line first. The caret does not wait in the space below it.
    let wrap = wrappedAt == lastUpdate ? 0.2 : 0
    let delay = max(wrap, plan.notBefore - lastUpdate)
    InkLayers.caret(caret, in: parent, tint: tint, start: lastUpdate, delay: delay)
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
    let moment = completion == nil ? plan.end : plan.readableAt
    guard field?.animatesInk == true, let end = moment else {
      return
    }

    let delay = max(0, end - CACurrentMediaTime())
    settle = Task { [weak self] in
      try? await Task.sleep(for: .seconds(delay))
      guard !Task.isCancelled, let self else {
        return
      }

      if completion != nil {
        concludeSuggestion()
      } else {
        cooling = nil
        plan.settle()
        requestLayout()
      }
    }
  }
}

// MARK: - Word masks

extension TranscriptMotion {
  private func paintWords(in parent: CALayer, geometry: TextGeometry) {
    guard let field else {
      return
    }

    let words = InkWords(plan: plan, text: field.plainText, geometry: geometry)
    let covered = words.paint(in: parent)
    guard !covered.isEmpty else {
      return
    }

    let mask = InkLayers.cutout(of: covered, in: field.bounds, visible: geometry.viewport)
    field.inkLayer?.mask = mask
    cutout = mask
  }
}
