import Foundation
import Testing

@testable import VoiceComposerDictation

struct LegacySpeechAccessTests {
  @Test(arguments: [("ru-KZ", "ru-RU"), ("en-DE", "en-US")])
  func acceptsTheSameLanguageInAnotherRegion(requested: String, model: String) async throws {
    // given
    let locale = Locale(identifier: requested)
    let recognized = Locale(identifier: model)
    var requestedAccess = false

    // when
    try await LegacySpeech.authorize(
      requested: locale,
      recognized: recognized,
      supportsOnDevice: true
    ) {
      requestedAccess = true
      return true
    }

    // then
    #expect(requestedAccess)
  }

  @Test(arguments: [
    ("ru-RU", "en-US", true),
    ("zh-Hans", "zh-HK", true),
    ("fr-FR", "fr-FR", false),
  ])
  func unavailableLocalRecognitionDoesNotRequestAccess(
    requested: String,
    model: String,
    supportsOnDevice: Bool
  ) async {
    // given
    let locale = Locale(identifier: requested)
    let recognized = Locale(identifier: model)
    var requestedAccess = false

    // when
    await #expect(throws: SpeechFailure.unavailable) {
      try await LegacySpeech.authorize(
        requested: locale,
        recognized: recognized,
        supportsOnDevice: supportsOnDevice
      ) {
        requestedAccess = true
        return false
      }
    }

    // then
    #expect(!requestedAccess)
  }
}
