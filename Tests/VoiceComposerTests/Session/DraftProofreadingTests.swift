import Foundation
import Testing
import VoiceComposerProofreading

@testable import VoiceComposer

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DraftProofreadingTests {
  private let english = Locale(identifier: "en-GB")
  private let russian = Locale(identifier: "ru-RU")
  private let message = "Please send me the document after the meeting tomorrow."

  @Test(arguments: ["ru-RU", "en-US", nil] as [String?])
  func aTranscriptAndAnEditUseTheirOwnLanguages(hint: String?) async throws {
    // given
    let proofreading = DraftProofreading()
    var state = ComposerState()
    state.configuration.locale = english
    let id = try state.record()
    state.stop(attempt: id)
    state.readyAudio(attempt: id)
    let text = "Завтра утром мы встретимся у входа в здание."
    let update = RecognitionUpdate.final(text, detectedLocale: hint.map(Locale.init(identifier:)))
    state.send(.recognized(attempt: id, update: update))
    state.send(.transcriptVisible(attempt: id))

    // when
    let spoken = await resolve(state, using: proofreading)
    state.send(.action(.editor(.openEditor(offset: 0))))
    state.send(.action(.editor(.edit(message, selection: .init(), composing: false))))
    let edited = await resolve(state, using: proofreading)

    // then
    #expect(spoken?.locale == Locale(identifier: "ru"))
    #expect(edited?.locale == english)
    #expect(state.canSubmit(.text))
  }

  @Test func theWholeMessageMattersAcrossTakes() async throws {
    // given
    var state = ComposerState()
    state.configuration.locale = english
    for text in [message, "Завтра я пришлю вам документы."] {
      let id = try state.record()
      state.stop(attempt: id)
      state.readyAudio(attempt: id)
      state.send(.recognized(attempt: id, update: .final(text, detectedLocale: english)))
      state.send(.transcriptVisible(attempt: id))
    }

    // when
    let options = await resolve(state, using: DraftProofreading())
    let configuration = try #require(options)

    // then
    let engine = Proofreader.onDevice
    let both = engine.isAvailable(for: english) && engine.isAvailable(for: Locale(identifier: "ru"))
    #expect(SystemMedia().supportsEnhancement(configuration) == both)
    #expect(state.canEdit)
    #expect(state.canSubmit(.text))
    #expect(state.canSubmit(.audio))
  }

  @Test func aReplacementImmediatelyInvalidatesThePreviousLanguage() async {
    // given
    let proofreading = DraftProofreading()
    var state = ComposerState()
    state.configuration.locale = english
    state.send(.externalText(message))
    let original = await resolve(state, using: proofreading)
    #expect(original?.locale == english)

    // when
    state.send(.externalText("Отправь мне документы после встречи."))
    proofreading.update(state) { Issue.record("Stale analysis refreshed the panel.") }
    #expect(proofreading.configuration(for: state) == nil)
    state.send(.externalText("OK"))
    let ambiguous = await resolve(state, using: proofreading)

    // then
    #expect(ambiguous == nil)
    #expect(state.canSubmit(.text))
  }

  @Test func customProofreadingReceivesTheWholeTextAndItsOwnLocale() async throws {
    // given
    var configuration = VoiceComposerConfiguration()
    configuration.locale = russian
    let draft = "Хорошо, please send it tomorrow."
    let expected = russian
    configuration.defaultProofreader = .custom(
      availability: { $0 == expected ? .available : .unsupportedLocale },
      proofread: { text, locale in
        #expect(locale == expected)
        #expect(text == draft)
        return text
      }
    )
    let panel = Panel()
    let session = VoiceComposerSession(media: SystemMedia())
    session.attach(panel, configuration: configuration)
    session.send(.externalText(draft))

    // when
    try #require(session.enhancementOffer == .available)
    session.send(.action(.editor(.enhance)))
    try await panel.waitFor(.editing, in: session)

    // then
    #expect(session.state.status == .noChanges)
    #expect(session.state.editor.text == draft)
    #expect(panel.errors.isEmpty)
  }

  private func resolve(
    _ state: ComposerState,
    using proofreading: DraftProofreading
  ) async -> VoiceComposerConfiguration? {
    await withCheckedContinuation { continuation in
      proofreading.update(state) { continuation.resume() }
    }

    return proofreading.configuration(for: state)
  }
}
