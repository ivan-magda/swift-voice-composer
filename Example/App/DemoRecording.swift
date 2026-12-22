import Foundation
import VoiceComposer

/// The demo keeps its own copy for as long as the entry is visible in this window.
final class DemoRecording: Sendable {
  let url: URL
  let duration: Duration

  private init(url: URL, duration: TimeInterval) {
    self.url = url
    self.duration = .seconds(duration)
  }

  @concurrent
  static func copy(_ recording: VoiceRecording) async throws -> DemoRecording {
    let destination = URL.temporaryDirectory.appending(path: "\(UUID()).m4a")
    let copy = DemoRecording(url: destination, duration: recording.duration)
    try FileManager.default.copyItem(at: recording.fileURL, to: destination)
    return copy
  }

  deinit {
    try? FileManager.default.removeItem(at: url)
  }
}
