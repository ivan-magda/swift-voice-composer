import Foundation
import Testing

@testable import VoiceComposerProofreading

struct AppleProofreadingTests {
  private let english = Locale(identifier: "en-US")

  @Test func aRejectedStructuredReplyCanRecoverWithPlainText() async throws {
    // given
    let text = "um call me at 6"

    // when
    let suggestion = try await AppleProofreading.suggestion(
      for: text,
      locale: english,
      structured: { "Call me at 7." },
      plain: { "Call me at 6." }
    )

    // then
    #expect(suggestion == "Call me at 6.")
  }

  @Test func thePlainReplyMustPassTheSameChecks() async {
    // given
    let text = "do not call"

    // when, then
    await #expect(throws: ProofreadingError.invalidResult) {
      try await AppleProofreading.suggestion(
        for: text,
        locale: english,
        structured: { throw GenerationFailure.refused },
        plain: { "Call." }
      )
    }
  }

  @Test func cancellationNeverStartsTheSecondRequest() async {
    // given
    let text = "hello"

    // when, then
    await #expect(throws: CancellationError.self) {
      try await AppleProofreading.suggestion(
        for: text,
        locale: english,
        structured: { throw CancellationError() },
        plain: {
          Issue.record("Cancelled generation was retried.")
          return "Hello."
        }
      )
    }
  }

  private enum GenerationFailure: Error {
    case refused
  }
}
