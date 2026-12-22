import Combine
import Foundation
import VoiceComposer

@MainActor
final class Inbox: ObservableObject, VoiceComposerViewDelegate {
  @Published var draft = ""
  @Published private(set) var result = "Send a message to see it here."
  private var audio: Data?

  func accept(_ output: VoiceComposerOutput) async throws {
    switch output {
    case .text(let text):
      audio = nil
      result = text
    case .audio(let recording):
      audio = try await Self.copy(recording.fileURL)
      result = "Received \(recording.duration.formatted()) seconds of audio."
    }
  }

  func voiceComposerView(
    _ view: VoiceComposerView,
    submit output: VoiceComposerOutput
  ) async throws {
    try await accept(output)
  }

  func voiceComposerViewDidChangeText(_ view: VoiceComposerView) {
    draft = view.text
  }
}

// MARK: - Temporary recording

extension Inbox {
  @concurrent
  private static func copy(_ url: URL) async throws -> Data {
    try Data(contentsOf: url)
  }
}
