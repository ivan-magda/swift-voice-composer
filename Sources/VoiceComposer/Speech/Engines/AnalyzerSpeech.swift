import AVFAudio
import Foundation
import Speech

@available(iOS 26, macOS 26, macCatalyst 26, *)
struct AnalyzerSpeech: SpeechInventory {
  enum Policy {
    case panel
    case standalone
  }

  @concurrent
  static func prepare(locale: Locale) async throws -> SpeechPipeline? {
    let candidate = await select(for: locale, policy: .panel)
    try Task.checkCancellation()

    return try candidate.map { try pipeline(for: $0.route, policy: .panel) }
  }

  static func availability(for locale: Locale) async -> DictationModel.Availability {
    guard let candidate = await select(for: locale, policy: .standalone) else {
      return .unsupported
    }

    let installation = DictationModel.Installation(route: candidate.route, inventory: Self())
    return installation.availability(for: candidate.status)
  }

  @concurrent
  static func prepareInstalled(_ route: SpeechRoute) async throws -> SpeechPipeline {
    let status = await Self().status(of: route)
    try Task.checkCancellation()

    switch status {
    case .installed:
      return try pipeline(for: route, policy: .standalone)
    case .unsupported:
      throw DictationError.unsupportedLocale
    case .unavailable:
      throw DictationError.recognitionUnavailable
    case .required, .pending:
      throw DictationError.modelNotInstalled
    }
  }
}

// MARK: - Module selection

@available(iOS 26, macOS 26, macCatalyst 26, *)
extension AnalyzerSpeech {
  struct Candidate {
    let route: SpeechRoute
    let status: SpeechAssetStatus
    let listed: Bool

    init(route: SpeechRoute, status: SpeechAssetStatus, listed: Bool) {
      self.route = route
      self.listed = listed

      // An unreserved regional variant can share an installed model. The analyzer can
      // use it offline even when AssetInventory still reports .supported for this app.
      self.status = listed && status == .required ? .installed : status
    }

    func ready(for policy: Policy) -> Bool {
      switch policy {
      case .panel:
        return listed
      case .standalone:
        return status == .installed
      }
    }
  }

  static func preferred(_ candidates: [Candidate], policy: Policy) -> Candidate? {
    let supported = candidates.filter { $0.status != .unsupported && $0.status != .unavailable }
    if let ready = supported.first(where: { $0.ready(for: policy) }) {
      return ready
    }

    if policy == .standalone, let pending = supported.first(where: { $0.status == .pending }) {
      return pending
    }

    if let candidate = supported.first(where: { $0.listed }) ?? supported.first {
      return candidate
    }

    return policy == .standalone ? candidates.first(where: { $0.status == .unavailable }) : nil
  }

  private static func select(for locale: Locale, policy: Policy) async -> Candidate? {
    var candidates: [Candidate] = []

    if SpeechTranscriber.isAvailable,
      let language = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
      policy == .panel || SpeechRoute.matches(locale, language)
    {
      let speech = await Self().candidate(for: .speech(language))
      if speech.ready(for: policy), speech.status != .unsupported, speech.status != .unavailable {
        return speech
      }

      candidates.append(speech)
    }

    // Panel startup throws on cancellation. A standalone lookup interprets nil as
    // an unsupported language, so it still needs to check the second recognizer.
    if policy == .panel && Task.isCancelled {
      return nil
    }

    if let language = await DictationTranscriber.supportedLocale(equivalentTo: locale),
      policy == .panel || SpeechRoute.matches(locale, language)
    {
      candidates.append(await Self().candidate(for: .dictation(language)))
    }

    return preferred(candidates, policy: policy)
  }

  private static func speechModule(_ locale: Locale) -> SpeechTranscriber {
    SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
  }

  private static func dictationModule(_ locale: Locale) -> DictationTranscriber {
    DictationTranscriber(
      locale: locale,
      contentHints: [],
      transcriptionOptions: [.punctuation],
      reportingOptions: [.volatileResults],
      attributeOptions: []
    )
  }
}

// MARK: - Standalone inventory

@available(iOS 26, macOS 26, macCatalyst 26, *)
extension AnalyzerSpeech {
  func status(of route: SpeechRoute) async -> SpeechAssetStatus {
    await candidate(for: route).status
  }

  private func candidate(for route: SpeechRoute) async -> Candidate {
    let status = await assetStatus(of: route)
    let listed: Bool
    switch route {
    case .speech(let locale):
      listed = await SpeechTranscriber.installedLocales.contains(locale)
    case .dictation(let locale):
      listed = await DictationTranscriber.installedLocales.contains(locale)
    case .legacy:
      listed = false
    }

    return Candidate(route: route, status: status, listed: listed)
  }

  private func assetStatus(of route: SpeechRoute) async -> SpeechAssetStatus {
    guard let module = module(for: route) else {
      return .unavailable
    }

    switch await AssetInventory.status(forModules: [module]) {
    case .installed:
      return .installed
    case .downloading:
      return .pending
    case .supported:
      return .required
    case .unsupported:
      return .unsupported
    @unknown default:
      return .unavailable
    }
  }

  func install(
    _ route: SpeechRoute,
    onProgress: @escaping @MainActor @Sendable (Double) -> Void
  ) async throws {
    guard let module = module(for: route) else {
      throw DictationError.recognitionUnavailable
    }

    do {
      try Task.checkCancellation()
      guard let request = try await AssetInventory.assetInstallationRequest(supporting: [module])
      else {
        return
      }

      try await ModelDownload.follow(request.progress) {
        try await request.downloadAndInstall()
      } report: { percent in
        await onProgress(Double(percent) / 100)
      }
    } catch {
      try Task.checkCancellation()
      throw Self.assetError(error) ?? DictationError.installationFailed
    }
  }

  private func module(for route: SpeechRoute) -> (any LocaleDependentSpeechModule)? {
    switch route {
    case .speech(let locale):
      return SpeechTranscriber.isAvailable ? Self.speechModule(locale) : nil
    case .dictation(let locale):
      return Self.dictationModule(locale)
    case .legacy:
      return nil
    }
  }

  private static func assetError(_ error: any Error) -> DictationError? {
    guard let error = error as? SFSpeechError else {
      return nil
    }

    switch error.code {
    case .tooManyAssetLocalesAllocated:
      return .reservationLimitReached
    case .cannotAllocateUnsupportedLocale:
      return .unsupportedLocale
    case .assetLocaleNotAllocated, .noModel:
      return .modelNotInstalled
    default:
      return nil
    }
  }
}

// MARK: - Panel setup

@available(iOS 26, macOS 26, macCatalyst 26, *)
extension AnalyzerSpeech {
  private static func preparePanel(
    module: some LocaleDependentSpeechModule,
    progress: SpeechProgress
  ) async throws {
    try Task.checkCancellation()
    await makeRoom(for: module)
    try Task.checkCancellation()

    if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
      try await progress.followDownload(of: request.progress) {
        try await request.downloadAndInstall()
      }
    }
  }

  /// The system lets an app reserve only a few locales, and reservations survive relaunch.
  /// Without a free one, a new language fails even when its model is installed.
  private static func makeRoom(for module: some LocaleDependentSpeechModule) async {
    let reserved = await AssetInventory.reservedLocales
    let needed = module.selectedLocales
    guard reserved.count >= AssetInventory.maximumReservedLocales,
      !needed.allSatisfy(reserved.contains),
      let spare = reserved.first(where: { !needed.contains($0) })
    else {
      return
    }

    await AssetInventory.release(reservedLocale: spare)
  }
}

// MARK: - Recognition

@available(iOS 26, macOS 26, macCatalyst 26, *)
extension AnalyzerSpeech {
  private static func pipeline(for route: SpeechRoute, policy: Policy) throws -> SpeechPipeline {
    switch route {
    case .speech(let locale):
      return pipeline(for: speechModule(locale), policy: policy) { $0.text }
    case .dictation(let locale):
      return pipeline(for: dictationModule(locale), policy: policy) { $0.text }
    case .legacy:
      throw SpeechFailure.unavailable
    }
  }

  private static func pipeline<Module: LocaleDependentSpeechModule>(
    for module: Module,
    policy: Policy,
    text: @escaping @Sendable (Module.Result) -> AttributedString
  ) -> SpeechPipeline {
    SpeechPipeline { samples, progress in
      if policy == .panel {
        try await preparePanel(module: module, progress: progress)
      }

      try Task.checkCancellation()
      guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
      else {
        throw SpeechFailure.unavailable
      }

      let analyzer = SpeechAnalyzer(modules: [module])
      let input = AnalyzerAudio(samples: samples, format: format)

      do {
        try await withTaskCancellationHandler {
          try await analyzer.prepareToAnalyze(in: format)
          try Task.checkCancellation()
          try await analyzer.start(inputSequence: input)
          await progress.ready()

          // Finishing closes publication. Already issued results can still be unread.
          async let finalized: Void = analyzer.finalizeAndFinishThroughEndOfInput()
          var transcript = SpeechTranscript()

          for try await result in module.results {
            try Task.checkCancellation()
            transcript.replace(result.range, with: String(text(result).characters))
            await progress.update(transcript.text)
          }

          try await finalized
        } onCancel: {
          Task {
            await analyzer.cancelAndFinishNow()
          }
        }
      } catch {
        throw assetError(error) ?? error
      }
    }
  }
}
