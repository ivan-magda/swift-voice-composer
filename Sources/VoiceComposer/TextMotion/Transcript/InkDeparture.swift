import QuartzCore

/// Text that leaves the field while its replacement comes into focus.
@MainActor
struct InkDeparture {
  private let image: InkBitmap
  private let viewport: CGRect
  private let time: TimeInterval

  init?(_ field: TranscriptField, revealing plan: WordReveal, at time: TimeInterval) {
    guard field.animatesInk, let geometry = TextGeometry(field) else {
      return nil
    }

    // Words that have not arrived yet were never seen and must not flash on their way out.
    let now = CACurrentMediaTime()
    let unseen = plan.arrivals.filter { $0.birth > now }.compactMap { geometry.textRange($0.range) }
    guard let bitmap = geometry.bitmap() else {
      return nil
    }

    image = bitmap.erasing(unseen.flatMap(geometry.rectangles))
    viewport = geometry.viewport
    self.time = time
  }

  /// The old words stay where the eye left them, even if the new text scrolls elsewhere.
  func draw(in parent: CALayer, over current: CGRect, ink: CGColor) {
    guard time + WordReveal.dissolve > CACurrentMediaTime() else {
      return
    }

    let place = image.moved(from: viewport.origin, to: current.origin)
    InkLayers.dissolve(place, in: parent, ink: ink, at: time)
  }
}
