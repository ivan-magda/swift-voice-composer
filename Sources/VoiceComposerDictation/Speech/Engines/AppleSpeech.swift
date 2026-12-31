import Foundation
import Speech

@MainActor
package enum AppleSpeech {
  package static func prepare(locale: Locale) async throws -> SpeechPipeline {
    try Task.checkCancellation()

    if #available(iOS 26, macOS 26, macCatalyst 26, *) {
      if let speech = try await AnalyzerSpeech.prepare(locale: locale) {
        try Task.checkCancellation()
        return speech
      }

      // Never introduce an unexpected legacy permission prompt as part of a fallback.
      guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
        throw SpeechFailure.unavailable
      }
    }

    return try await LegacySpeech.prepare(locale: locale)
  }
}
