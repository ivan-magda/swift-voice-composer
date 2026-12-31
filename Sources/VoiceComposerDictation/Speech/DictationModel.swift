import Foundation

/// An on-device recognizer and its selected language.
///
/// Ask for availability when the user selects a language. Keep the returned model to start
/// dictation. Each start checks that the same configuration is still available.
public struct DictationModel: Sendable {
  enum Route: Sendable {
    case apple(SpeechRoute)
    case custom(SpeechRecognition.Model)
  }

  let route: Route

  init(route: SpeechRoute) {
    self.route = .apple(route)
  }

  init(custom: SpeechRecognition.Model) {
    route = .custom(custom)
  }

  /// The resolved locale, or the starting language for automatic detection.
  public var locale: Locale {
    switch route {
    case .apple(let route):
      route.locale
    case .custom(let model):
      model.locale
    }
  }

  /// What the app can do with the selected language on this device.
  public enum Availability: Sendable {
    /// The assets for this model are installed.
    case installed(DictationModel)

    /// Setup may need a download. Ask the user before calling `install`.
    case installationRequired(Installation)

    /// The system is downloading assets or waiting for a chance to retry.
    case installationPending(Installation)

    /// The older recognizer supports on-device recognition. The system manages its assets
    /// and doesn't expose installation status or a download request.
    case systemManaged(DictationModel)

    /// The language or writing system isn't supported.
    case unsupported

    /// On-device recognition is unavailable. This may change later.
    case unavailable
  }

  /// Chooses a recognizer without prompting for permissions, reserving a language, or
  /// requesting installation. A check does not guarantee microphone or speech access.
  @concurrent
  public static func availability(for locale: Locale = .current) async -> Availability {
    if #available(iOS 26, macOS 26, macCatalyst 26, *) {
      return await AnalyzerSpeech.availability(for: locale)
    }

    return LegacySpeech.availability(for: locale)
  }

  /// Checks a specific on-device engine. A later installation or start stays bound to the
  /// selected model, even if the resolver would now choose a different one.
  @concurrent
  public static func availability(
    for locale: Locale = .current,
    using recognition: SpeechRecognition
  ) async -> Availability {
    guard let resolve = recognition.resolve else {
      return await availability(for: locale)
    }

    switch await resolve(locale) {
    case .model(let model):
      return await Installation(custom: model).availability()
    case .unsupported:
      return .unsupported
    case .unavailable:
      return .unavailable
    }
  }

  @MainActor
  func prepare() async throws -> SpeechPipeline {
    try Task.checkCancellation()

    switch route {
    case .custom(let model):
      return try await model.prepare(allowInstallation: false)
    case .apple(.legacy(let locale)):
      return try await LegacySpeech.prepare(locale: locale, requireExactMatch: true)
    case .apple(let route):
      if #available(iOS 26, macOS 26, macCatalyst 26, *) {
        return try await AnalyzerSpeech.prepareInstalled(route)
      }

      throw DictationError.recognitionUnavailable
    }
  }
}

// MARK: - Installation

extension DictationModel {
  /// A setup request bound to one recognizer and locale. Obtaining it has no side effects.
  public struct Installation: Sendable {
    private let model: DictationModel
    private let check: @Sendable () async -> SpeechAssetStatus
    private let installAssets:
      @Sendable (
        @escaping @MainActor @Sendable (Double) -> Void
      ) async throws -> Void

    init(route: SpeechRoute, inventory: any SpeechInventory) {
      model = DictationModel(route: route)
      check = { await inventory.status(of: route) }
      installAssets = { onProgress in
        try await inventory.install(route, onProgress: onProgress)
      }
    }

    init(custom: SpeechRecognition.Model) {
      model = DictationModel(custom: custom)
      check = custom.status
      installAssets = custom.install
    }

    /// The language and region to show when asking for permission to download.
    public var locale: Locale {
      model.locale
    }

    /// Checks this exact configuration, including a deferred download, without starting one.
    @concurrent
    public func availability() async -> Availability {
      let status = await check()
      return availability(for: status)
    }

    /// Requests installation and returns the model once the system confirms it's ready.
    ///
    /// Call only with the user's consent and when your app allows downloads. The system may
    /// retry a submitted request later, even after the task fails or is cancelled.
    /// The progress callback runs on the main actor with fractions from zero to one.
    /// Installation doesn't use the microphone or start recognition.
    @concurrent
    public func install(
      onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> DictationModel {
      try Task.checkCancellation()
      let status = await check()
      try Task.checkCancellation()

      switch status {
      case .installed:
        break
      case .unsupported:
        throw DictationError.unsupportedLocale
      case .unavailable:
        throw DictationError.recognitionUnavailable
      case .required, .pending:
        try await installAssets { fraction in
          // Only the confirmation below can report that installation has completed.
          if (0..<1).contains(fraction) {
            onProgress(fraction)
          }
        }
        try Task.checkCancellation()

        let confirmed = await check()
        try Task.checkCancellation()

        guard confirmed == .installed else {
          throw DictationError.installationFailed
        }
      }

      await onProgress(1)
      return model
    }

    func availability(for status: SpeechAssetStatus) -> Availability {
      switch status {
      case .installed:
        return .installed(model)
      case .required:
        return .installationRequired(self)
      case .pending:
        return .installationPending(self)
      case .unsupported:
        return .unsupported
      case .unavailable:
        return .unavailable
      }
    }
  }
}

// MARK: - Speech assets

enum SpeechRoute: Sendable, Equatable {
  case speech(Locale)
  case dictation(Locale)
  case legacy(Locale)

  var locale: Locale {
    switch self {
    case .speech(let locale), .dictation(let locale), .legacy(let locale):
      return locale
    }
  }

  static func matches(_ requested: Locale, _ resolved: Locale) -> Bool {
    let target = Locale.Language(identifier: requested.language.maximalIdentifier)
    let actual = Locale.Language(identifier: resolved.language.maximalIdentifier)

    return target.languageCode == actual.languageCode && target.script == actual.script
  }
}

typealias SpeechAssetStatus = SpeechRecognition.Status

protocol SpeechInventory: Sendable {
  func status(of route: SpeechRoute) async -> SpeechAssetStatus

  func install(
    _ route: SpeechRoute,
    onProgress: @escaping @MainActor @Sendable (Double) -> Void
  ) async throws
}
