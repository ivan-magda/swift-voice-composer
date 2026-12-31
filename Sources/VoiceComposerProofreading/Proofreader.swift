import Foundation

/// Proofreads plain text with an explicitly chosen engine.
///
/// Use ``onDevice`` for Apple Intelligence or ``custom(availability:validation:proofread:)``
/// for your own service. A request never switches engines.
public struct Proofreader: Sendable {
  /// Whether this engine can be used with the requested language right now.
  #if hasAttribute(nonexhaustive)
    @nonexhaustive
  #endif
  public enum Availability: Sendable, Equatable {
    /// The engine can accept a request. Generation can still fail.
    case available
    /// The requested language isn't supported.
    case unsupportedLocale
    /// The engine is unavailable for another reason, such as a missing sign-in.
    case unavailable

    /// The system predates the on-device model.
    case unsupportedSystem
    /// This device doesn't support Apple Intelligence.
    case unsupportedDevice
    /// Apple Intelligence isn't turned on.
    case intelligenceDisabled
    /// The system hasn't finished preparing the model.
    case modelNotReady
  }

  package let usesDraftLanguage: Bool
  private let check: @Sendable (Locale) -> Availability
  private let perform: @Sendable (String, Locale) async throws -> String

  /// The local Apple model. Requires Apple Intelligence and a supported language on version 26
  /// or later. Fixes capitalization and punctuation and removes hesitations and repetitions.
  /// Both generation attempts use ``Validation/preserveWords``.
  public static let onDevice = Proofreader(
    usesDraftLanguage: true,
    check: AppleProofreading.availability,
    perform: { try await AppleProofreading.proofread($0, locale: $1) }
  )

  /// Check all detected languages again at request time. No single language's filler
  /// words are safe to drop from a multilingual message.
  package static func onDevice(for language: ProofreadingLanguage) -> Proofreader {
    guard language.locales.count > 1 else {
      return .onDevice
    }

    return Proofreader(
      usesDraftLanguage: true,
      check: { _ in language.availability(using: AppleProofreading.availability) },
      perform: { text, _ in
        try await AppleProofreading.proofread(text, locale: nil)
      }
    )
  }

  /// Creates a proofreader backed by your function, independent of Apple Intelligence.
  ///
  /// The availability check runs synchronously, including when the panel updates. Read local
  /// state only. By default the function is always offered, and its errors pass through.
  /// If you send text to a server, make that clear to the user before they opt in.
  public static func custom(
    availability: @escaping @Sendable (Locale) -> Availability = { _ in .available },
    validation: Validation = .nonBlank,
    proofread: @escaping @Sendable (String, Locale) async throws -> String
  ) -> Proofreader {
    Proofreader(usesDraftLanguage: false, check: availability) { text, locale in
      let result = try await proofread(text, locale)
      try Task.checkCancellation()

      return try validation.verified(result, against: text, locale: locale)
    }
  }

  /// Checks the engine without starting a request.
  public func availability(for locale: Locale = .current) -> Availability {
    check(locale)
  }

  /// Whether to offer proofreading for this language.
  public func isAvailable(for locale: Locale = .current) -> Bool {
    availability(for: locale) == .available
  }

  /// Returns a checked suggestion, which may be identical to the input.
  ///
  /// Blank input is returned unchanged without invoking the engine. Cancelling the task discards
  /// a late result and throws `CancellationError`. Check the draft revision before applying a
  /// suggestion if editing can continue during the request.
  @concurrent
  public func proofread(_ text: String, locale: Locale = .current) async throws -> String {
    try Task.checkCancellation()

    guard !text.allSatisfy(\.isWhitespace) else {
      return text
    }

    guard isAvailable(for: locale) else {
      throw ProofreadingError.unavailable
    }

    do {
      let result = try await perform(text, locale)
      try Task.checkCancellation()
      return result
    } catch {
      try Task.checkCancellation()
      throw error
    }
  }
}

/// A request that couldn't produce a usable suggestion. Custom engines can also throw their
/// own errors. Cancellation is reported separately as `CancellationError`.
#if hasAttribute(nonexhaustive)
  @nonexhaustive
#endif
public enum ProofreadingError: Error, Equatable, Sendable {
  /// Check the engine's current availability for this language.
  case unavailable
  /// The request and response didn't fit in the on-device model's context.
  case textTooLong
  /// The on-device model couldn't generate a suggestion.
  case generationFailed
  /// The reply was blank or failed the selected validation.
  case invalidResult
}
