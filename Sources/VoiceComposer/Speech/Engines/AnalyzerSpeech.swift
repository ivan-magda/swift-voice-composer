import AVFAudio
import Foundation
import Speech

@available(iOS 26, macOS 26, macCatalyst 26, *)
enum AnalyzerSpeech {
  @concurrent
  static func prepare(locale: Locale) async throws -> SpeechPipeline? {
    let speech = await transcriptionModule(locale: locale)
    if let speech, await SpeechTranscriber.installedLocales.contains(speech.locale) {
      return pipeline(for: speech.module) { $0.text }
    }

    try Task.checkCancellation()
    let installedLocales = await DictationTranscriber.installedLocales
    if let language = await DictationTranscriber.supportedLocale(equivalentTo: locale),
      speech == nil || installedLocales.contains(language)
    {
      let module = DictationTranscriber(
        locale: language,
        contentHints: [],
        transcriptionOptions: [.punctuation],
        reportingOptions: [.volatileResults],
        attributeOptions: []
      )
      if await AssetInventory.status(forModules: [module]) != .unsupported {
        return pipeline(for: module) { $0.text }
      }
    }

    if let speech {
      return pipeline(for: speech.module) { $0.text }
    }

    return nil
  }
}

// MARK: - Module selection

@available(iOS 26, macOS 26, macCatalyst 26, *)
extension AnalyzerSpeech {
  private static func transcriptionModule(
    locale: Locale
  ) async -> (locale: Locale, module: SpeechTranscriber)? {
    guard SpeechTranscriber.isAvailable,
      let language = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
    else {
      return nil
    }

    let module = SpeechTranscriber(locale: language, preset: .progressiveTranscription)
    guard await AssetInventory.status(forModules: [module]) != .unsupported else {
      return nil
    }

    return (language, module)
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

  private static func pipeline<Module: LocaleDependentSpeechModule>(
    for module: Module,
    text: @escaping @Sendable (Module.Result) -> AttributedString
  ) -> SpeechPipeline {
    SpeechPipeline { samples, progress in
      await makeRoom(for: module)

      if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
        try Task.checkCancellation()
        try await progress.followDownload(of: request.progress) {
          try await request.downloadAndInstall()
        }
      }

      try Task.checkCancellation()

      guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
      else {
        throw SpeechFailure.unavailable
      }

      let analyzer = SpeechAnalyzer(modules: [module])
      let input = AnalyzerAudio(samples: samples, format: format)

      try await withTaskCancellationHandler {
        try await analyzer.prepareToAnalyze(in: format)
        try Task.checkCancellation()
        try await analyzer.start(inputSequence: input)
        await progress.ready()

        // Finishing the analyzer closes publication. Already issued results can still be unread.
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
    }
  }
}
