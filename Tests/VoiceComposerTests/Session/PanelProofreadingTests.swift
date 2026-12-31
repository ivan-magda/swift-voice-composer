import Foundation
import Testing
import VoiceComposerProofreading

@testable import VoiceComposer

@MainActor
struct PanelProofreadingTests {
  @Test(arguments: [false, true])
  func mixedTakesReturnToTheConfiguredProofreadingLanguage(failed: Bool) throws {
    // given
    var state = ComposerState()
    let fallback = Locale(identifier: "en-US")
    let russian = Locale(identifier: "ru-RU")
    state.configuration.locale = fallback
    let first = try state.record()
    state.stop(attempt: first)
    state.readyAudio(attempt: first)
    state.send(.recognized(attempt: first, update: .final("Привет", detectedLocale: russian)))
    state.send(.transcriptVisible(attempt: first))
    #expect(state.enhancementConfiguration.locale == russian)

    // when
    let second = try state.record()
    state.stop(attempt: second)
    state.readyAudio(attempt: second)
    if failed {
      state.send(.recognized(attempt: second, update: .partial("Привіт")))
      state.send(.recognized(attempt: second, update: .timedOut))
    } else {
      let ukrainian = Locale(identifier: "uk-UA")
      state.send(.recognized(attempt: second, update: .final("Привіт", detectedLocale: ukrainian)))
    }

    // then
    #expect(state.enhancementConfiguration.locale == fallback)
  }

  @Test func aSilentContinuationKeepsTheLanguageOfTheTextInTheEditor() throws {
    // given
    var state = ComposerState()
    state.configuration.locale = Locale(identifier: "en-US")
    let russian = Locale(identifier: "ru-RU")
    let spoken = try state.record()
    state.stop(attempt: spoken)
    state.readyAudio(attempt: spoken)
    state.send(.recognized(attempt: spoken, update: .final("Привет", detectedLocale: russian)))
    state.send(.transcriptVisible(attempt: spoken))

    // when
    let silent = try state.record()
    state.stop(attempt: silent)
    state.readyAudio(attempt: silent)
    state.send(.recognized(attempt: silent, update: .final("")))
    state.send(.action(.editor(.openEditor(offset: 0))))

    // then
    #expect(state.canEnhance)
    #expect(state.editor.text == "Привет")
    #expect(state.enhancementConfiguration.locale == russian)
  }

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
