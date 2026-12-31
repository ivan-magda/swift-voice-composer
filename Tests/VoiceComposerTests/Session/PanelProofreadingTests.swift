import Foundation
import Testing
import VoiceComposerProofreading

@testable import VoiceComposer

@MainActor
struct PanelProofreadingTests {
  @Test func automaticUsesThePanelLanguageForAvailabilityAndCorrections() async throws {
    // given
    let media = SystemMedia()
    let german = Locale(identifier: "de-DE")
    var configuration = VoiceComposerConfiguration()
    configuration.defaultProofreader = .custom(
      availability: { locale in
        locale == german ? .available : .unsupportedLocale
      },
      proofread: { text, locale in
        #expect(locale == german)
        return text + "!"
      }
    )

    // when
    configuration.locale = Locale(identifier: "en-US")
    let offeredInEnglish = media.supportsEnhancement(configuration)

    configuration.locale = german
    let offeredInGerman = media.supportsEnhancement(configuration)
    let result = try await media.improve("Hallo", configuration: configuration)

    // then
    #expect(!offeredInEnglish)
    #expect(offeredInGerman)
    #expect(result == "Hallo!")
  }

  @Test func customEnhancementOverridesAnUnavailableDefault() async throws {
    // given
    let media = SystemMedia()
    var configuration = VoiceComposerConfiguration()
    configuration.defaultProofreader = .custom(
      availability: { _ in .unsupportedLocale },
      proofread: { text, _ in text }
    )

    configuration.textEnhancement = .custom { text, _ in
      text.replacingOccurrences(of: "recieved", with: "received")
    }

    // when
    let offered = media.supportsEnhancement(configuration)
    let result = try await media.improve("I recieved it.", configuration: configuration)

    // then
    #expect(offered)
    #expect(result == "I received it.")
  }
}
