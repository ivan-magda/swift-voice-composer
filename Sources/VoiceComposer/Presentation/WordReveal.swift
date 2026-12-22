import Foundation

/// Word spans use UTF-16 offsets to match the ranges in both native text systems.
struct WordReveal {
  let ranges: [NSRange]
  let interval: TimeInterval
  let duration: TimeInterval

  init(replacing previous: String, with text: String, suggestion: Bool) {
    let source = text as NSString
    let shared = suggestion ? "" : previous.commonPrefix(with: text)
    let prefix = (shared as NSString).length
    var changed: [NSRange] = []
    var start = 0
    while start < source.length {
      let range = source.rangeOfCharacter(
        from: .whitespacesAndNewlines,
        range: NSRange(location: start, length: source.length - start)
      )
      let end = range.location == NSNotFound ? source.length : range.location
      if end > prefix && end > start {
        changed.append(NSRange(location: start, length: end - start))
      }

      start = end + 1
    }

    ranges = changed
    let count = Double(max(1, changed.count))
    interval = suggestion ? min(0.095, 1.55 / count) : min(0.06, 0.55 / count)
    duration = interval * (count - 1) + 0.21
  }
}
