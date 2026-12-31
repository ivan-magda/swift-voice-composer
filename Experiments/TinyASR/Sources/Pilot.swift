import Foundation

enum Pilot {
  @concurrent
  static func run(mode: Mode, assets: URL) async throws -> String {
    let directory = assets.appending(path: "clips")
    let clips = try FileManager.default.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: nil
    )
    .filter { $0.pathExtension == "wav" }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard !clips.isEmpty else {
      throw ReplayError.noClips
    }

    let engine: TinyEngine?
    if mode == .apple {
      engine = nil
    } else {
      engine = try TinyEngine(
        directory: assets.appending(path: "models"),
        detectLanguage: mode == .auto
      )
    }

    var rows = ["mode\tclip\troute\tfirst_ms\tfinal_ms\terrors\twords\tlast_token_match\ttext"]
    for url in clips {
      try Task.checkCancellation()
      do {
        let clip = try Clip(url: url)
        let measurement = try await Replay().run(clip, mode: mode, engine: engine)
        rows.append(row(mode: mode, clip: clip, measurement: measurement))
      } catch {
        try Task.checkCancellation()
        rows.append(
          "\(mode.rawValue)\t\(url.deletingPathExtension().lastPathComponent)\tERROR\t\t\t\t\t\t\(error)"
        )
      }
    }

    return rows.joined(separator: "\n")
  }
}

// MARK: - Scoring

extension Pilot {
  private static func row(mode: Mode, clip: Clip, measurement: Measurement) -> String {
    let expected = words(clip.reference)
    let actual = words(measurement.text)
    let text = measurement.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return [
      mode.rawValue,
      clip.name,
      measurement.route,
      measurement.firstWord.map(milliseconds) ?? "",
      milliseconds(measurement.afterStop),
      String(editDistance(expected, actual)),
      String(expected.count),
      String(expected.last == actual.last),
      text,
    ].joined(separator: "\t")
  }

  private static func milliseconds(_ duration: Duration) -> String {
    let parts = duration.components
    return String(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
  }

  private static func words(_ text: String) -> [Substring] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }
  }

  private static func editDistance(_ reference: [Substring], _ transcript: [Substring]) -> Int {
    var previous = Array(0...transcript.count)
    for (index, word) in reference.enumerated() {
      var current = [index + 1]
      for (column, candidate) in transcript.enumerated() {
        let substitution = previous[column] + (word == candidate ? 0 : 1)
        current.append(min(substitution, previous[column + 1] + 1, current[column] + 1))
      }

      previous = current
    }

    return previous[transcript.count]
  }
}
