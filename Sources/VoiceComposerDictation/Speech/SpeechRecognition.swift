import Foundation

/// Selects an on-device recognizer for a language.
///
/// The panel can install missing assets automatically. A standalone editor checks
/// ``DictationModel/availability(for:using:)`` and controls installation itself.
public struct SpeechRecognition: Sendable {
  let resolve: (@Sendable (Locale) async -> Resolution)?

  /// Apple Speech, with the system's on-device language support.
  public static let apple = Self(resolve: nil)

  /// Selects a local model without downloading it, asking for permissions or starting capture.
  /// The resolver may treat the requested locale as a hint for automatic language detection.
  public static func custom(
    _ resolve: @escaping @Sendable (Locale) async -> Resolution
  ) -> Self {
    Self(resolve: resolve)
  }

  /// The outcome of selecting an engine and its assets.
  public enum Resolution: Sendable {
    case model(Model)
    case unsupported
    case unavailable
  }

  /// The state of the assets for one selected model.
  public enum Status: Sendable {
    case installed
    case required
    case pending
    case unsupported
    case unavailable
  }

  /// A recognizer bound to one configuration. Capture the same asset identifiers and
  /// versions in all three operations, even when a new model is released during setup.
  public struct Model: Sendable {
    let locale: Locale
    let status: @Sendable () async -> Status
    let install: @Sendable (@escaping @MainActor @Sendable (Double) -> Void) async throws -> Void
    let transcribe: @Sendable (Audio, Progress) async throws -> String

    /// - Parameters:
    ///   - locale: The resolved or starting locale for this configuration.
    ///   - status: Check local files without starting an installation.
    ///   - install: Install or join a pending installation, reporting fractions from zero
    ///     to one. Return only when the model can be used offline.
    ///   - transcribe: Consume one stream on device, publishing text revisions. After the
    ///     last batch, drain the recognizer and return the complete final transcript.
    ///     Respect task cancellation and never request a download during transcription.
    public init(
      locale: Locale,
      status: @escaping @Sendable () async -> Status,
      install:
        @escaping @Sendable (
          @escaping @MainActor @Sendable (Double) -> Void
        ) async throws -> Void,
      transcribe: @escaping @Sendable (Audio, Progress) async throws -> String
    ) {
      self.locale = locale
      self.status = status
      self.install = install
      self.transcribe = transcribe
    }
  }

  /// A single take of mono floating-point PCM in capture order.
  public struct Audio: Sendable {
    /// Frames per second before any engine-specific conversion.
    public let sampleRate = RecordingLimit.sampleRate

    /// Consume this stream once. Stopping capture closes it after the final samples.
    public let samples: AsyncStream<[Float]>
  }

  /// Reports revisions for the current take.
  public struct Progress: Sendable {
    let speech: SpeechProgress

    /// Replaces the entire provisional transcript, including any words revised or removed.
    public func update(_ text: String) async {
      await speech.update(text)
    }

    /// Records the locale to deliver with the final result, if the recognizer identified it.
    public func detected(_ locale: Locale) async {
      await speech.detected(locale)
    }
  }
}

// MARK: - Panel preparation

extension SpeechRecognition {
  @concurrent
  package func preparePanel(locale: Locale) async throws -> SpeechPipeline {
    guard let resolve else {
      return try await AppleSpeech.prepare(locale: locale)
    }

    try Task.checkCancellation()
    let resolution = await resolve(locale)
    try Task.checkCancellation()

    switch resolution {
    case .model(let model):
      return try await model.prepare(allowInstallation: true)
    case .unsupported:
      throw DictationError.unsupportedLocale
    case .unavailable:
      throw DictationError.recognitionUnavailable
    }
  }
}

// MARK: - Recognition

extension SpeechRecognition.Model {
  @concurrent
  func prepare(allowInstallation: Bool) async throws -> SpeechPipeline {
    let current = await status()
    try Task.checkCancellation()

    switch current {
    case .unsupported:
      throw DictationError.unsupportedLocale
    case .unavailable:
      throw DictationError.recognitionUnavailable
    case .required, .pending:
      guard allowInstallation else {
        throw DictationError.modelNotInstalled
      }
    case .installed:
      break
    }

    return SpeechPipeline { samples, progress in
      if current != .installed {
        progress.downloadingModel(percent: 0)
        let request = DictationModel.Installation(custom: self)
        _ = try await request.install { fraction in
          progress.downloadingModel(percent: Int(fraction * 100))
        }
        try Task.checkCancellation()
      }

      await progress.ready()
      let text = try await transcribe(
        SpeechRecognition.Audio(samples: samples),
        SpeechRecognition.Progress(speech: progress)
      )
      try Task.checkCancellation()
      await progress.update(text)
    }
  }
}
