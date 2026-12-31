import Foundation
import VoiceComposerProofreading

#if canImport(VoiceComposer) || canImport(VoiceComposerAudioIO)
  #error("Standalone proofreading must build without the panel or audio engine.")
#endif

@main
struct ProofreadingApp {
  static func main() async throws {
    let locale = Locale.current
    let proofreader = Proofreader.onDevice

    if proofreader.isAvailable(for: locale) {
      print(try await proofreader.proofread("hello", locale: locale))
    }

    let custom = Proofreader.custom { text, _ in
      text.capitalized
    }
    print(try await custom.proofread("hello"))
  }
}
