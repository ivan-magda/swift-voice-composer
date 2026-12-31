import Foundation
import Testing
import VoiceComposerProofreading

struct ProofreaderTests {
  @Test func blankInputNeverReachesTheService() async throws {
    // given
    let proofreader = Proofreader.custom { _, _ in
      Issue.record("Blank text was sent to the service.")
      return "unexpected"
    }

    // when
    let result = try await proofreader.proofread(" \n")

    // then
    #expect(result == " \n")
  }

  @Test func unsupportedLanguageBlocksTheRequest() async {
    // given
    let proofreader = Proofreader.custom(
      availability: { _ in .unsupportedLocale },
      proofread: { _, _ in
        Issue.record("An unavailable service received the draft.")
        return "unexpected"
      }
    )

    // when
    let status = proofreader.availability()

    // then
    #expect(status == .unsupportedLocale)
    await #expect(throws: ProofreadingError.unavailable) {
      try await proofreader.proofread("private")
    }
  }

  @Test func aCustomServiceCanCorrectSpellingOrRequireTheOriginalWords() async throws {
    // given
    let service: @Sendable (String, Locale) async throws -> String = { _, _ in
      "I received it."
    }
    let standard = Proofreader.custom(proofread: service)
    let strict = Proofreader.custom(validation: .preserveWords, proofread: service)

    // when
    let corrected = try await standard.proofread("i recieved it")

    // then
    #expect(corrected == "I received it.")
    await #expect(throws: ProofreadingError.invalidResult) {
      try await strict.proofread("i recieved it")
    }
  }

  @Test func aBlankReplyFailsEvenWithoutWordChecks() async {
    // given
    let proofreader = Proofreader.custom { _, _ in " \n" }

    // when, then
    await #expect(throws: ProofreadingError.invalidResult) {
      try await proofreader.proofread("hello")
    }
  }

  @Test func serviceErrorsRetainTheirType() async {
    // given
    let proofreader = Proofreader.custom { _, _ in
      throw ServiceError.signInRequired
    }

    // when, then
    await #expect(throws: ServiceError.signInRequired) {
      try await proofreader.proofread("hello")
    }
  }

  @Test(arguments: [true, false])
  func cancellationWinsOverALateReplyOrServiceError(serviceFailed: Bool) async {
    // given
    let proofreader = Proofreader.custom { _, _ in
      withUnsafeCurrentTask { $0?.cancel() }
      if serviceFailed {
        throw ServiceError.signInRequired
      }
      return "Hello!"
    }

    // when
    let request = Task {
      try await proofreader.proofread("hello")
    }

    // then
    await #expect(throws: CancellationError.self) {
      try await request.value
    }
  }

  private enum ServiceError: Error {
    case signInRequired
  }
}
