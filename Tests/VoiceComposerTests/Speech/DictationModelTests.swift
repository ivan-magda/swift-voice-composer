import Foundation
import Testing

@testable import VoiceComposerDictation

@Suite(.timeLimit(.minutes(1)))
struct DictationModelTests {
  @available(iOS 26, macOS 26, macCatalyst 26, *)
  @Test
  func aLocallyInstalledLanguageCanRunWithoutAnAppReservation() {
    // given
    let speech = SpeechRoute.speech(Locale(identifier: "en-GB"))
    let dictation = SpeechRoute.dictation(Locale(identifier: "en-GB"))
    let candidates = [
      AnalyzerSpeech.Candidate(route: speech, status: .required, listed: true),
      AnalyzerSpeech.Candidate(route: dictation, status: .installed, listed: true),
    ]

    // when
    let standalone = AnalyzerSpeech.preferred(candidates, policy: .standalone)
    let panel = AnalyzerSpeech.preferred(candidates, policy: .panel)

    // then
    #expect(standalone?.route == speech)
    #expect(standalone?.status == .installed)
    #expect(panel?.route == speech)
  }

  @available(iOS 26, macOS 26, macCatalyst 26, *)
  @Test(arguments: [SpeechAssetStatus.pending, .unavailable])
  func preservesADeferredOrTemporarilyUnavailableRecognizer(status: SpeechAssetStatus) {
    // given
    let speech = SpeechRoute.speech(Locale(identifier: "de-DE"))
    let dictation = SpeechRoute.dictation(Locale(identifier: "de-DE"))
    let candidates = [
      AnalyzerSpeech.Candidate(route: speech, status: .unsupported, listed: true),
      AnalyzerSpeech.Candidate(route: dictation, status: status, listed: false),
    ]

    // when
    let selection = AnalyzerSpeech.preferred(candidates, policy: .standalone)

    // then
    #expect(selection?.route == dictation)
  }

  @Test
  @MainActor
  func checkingAPendingInstallationKeepsItsExactRecognizerWithoutRetrying() async throws {
    // given
    let route = SpeechRoute.dictation(Locale(identifier: "de-AT"))
    let inventory = Inventory(status: .pending)
    let request = DictationModel.Installation(route: route, inventory: inventory)

    // when
    let availability = await request.availability()

    // then
    guard case .installationPending(let pending) = availability else {
      Issue.record("Expected the original pending installation")
      return
    }

    #expect(await inventory.installations.isEmpty)
    #expect(pending.locale == Locale(identifier: "de-AT"))

    // when
    var progress: [Double] = []
    let installed = try await pending.install { progress.append($0) }

    // then
    #expect(await inventory.installations == [route])
    #expect(installed.route == route)
    #expect(progress == [0, 0.5, 1])
  }

  @Test
  func setupThatFinishedDuringConsentDoesNotRequestAnotherDownload() async throws {
    // given
    let route = SpeechRoute.speech(Locale(identifier: "de-DE"))
    let inventory = Inventory(status: .required)
    let request = DictationModel.Installation(route: route, inventory: inventory)
    await inventory.setStatus(.installed)

    // when
    let model = try await request.install()

    // then
    #expect(model.route == route)
    #expect(await inventory.installations.isEmpty)
  }

  @Test
  @MainActor
  func anUnconfirmedInstallationDoesNotReportCompletion() async {
    // given
    let route = SpeechRoute.speech(Locale(identifier: "de-DE"))
    let inventory = Inventory(status: .required, afterInstallation: .pending)
    let request = DictationModel.Installation(route: route, inventory: inventory)
    var progress: [Double] = []

    // when
    await #expect(throws: DictationError.installationFailed) {
      try await request.install { progress.append($0) }
    }

    // then
    #expect(!progress.contains(1))
  }

  @Test
  func cancelledSetupDoesNotStartADownloadAfterTheCheck() async {
    // given
    let route = SpeechRoute.speech(Locale(identifier: "de-DE"))
    let inventory = Inventory(status: .required)
    let request = DictationModel.Installation(route: route, inventory: inventory)
    let (checking, started) = AsyncStream.makeStream(of: Void.self)
    let (waiting, resume) = AsyncStream.makeStream(of: Void.self)
    await inventory.beforeStatus {
      started.finish()
      for await _ in waiting {}
    }

    let setup = Task { try await request.install() }
    for await _ in checking {}

    // when
    setup.cancel()
    resume.finish()

    // then
    await #expect(throws: CancellationError.self) {
      try await setup.value
    }
    #expect(await inventory.installations.isEmpty)
  }
}

// MARK: - Scripted assets

/// Supplies each asset state and records installation requests without invoking system services.
private actor Inventory: SpeechInventory {
  private(set) var installations: [SpeechRoute] = []

  private var current: SpeechAssetStatus
  private let afterInstallation: SpeechAssetStatus
  private var beforeCheck: (@Sendable () async -> Void)?

  init(status: SpeechAssetStatus, afterInstallation: SpeechAssetStatus = .installed) {
    current = status
    self.afterInstallation = afterInstallation
  }

  func setStatus(_ status: SpeechAssetStatus) {
    current = status
  }

  func beforeStatus(_ operation: @escaping @Sendable () async -> Void) {
    beforeCheck = operation
  }

  func status(of route: SpeechRoute) async -> SpeechAssetStatus {
    await beforeCheck?()
    return current
  }

  func install(
    _ route: SpeechRoute,
    onProgress: @escaping @MainActor @Sendable (Double) -> Void
  ) async throws {
    installations.append(route)
    await onProgress(0)
    await onProgress(0.5)
    current = afterInstallation
  }
}
