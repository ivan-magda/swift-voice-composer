import AVFAudio
import Foundation
import Speech

actor LegacySpeech {
  private let recognizer: SFSpeechRecognizer
  private let request = SFSpeechAudioBufferRecognitionRequest()
  private var endedInput = false

  private struct Result: Sendable {
    let words: String
    let range: Range<TimeInterval>?
    let hasMetadata: Bool
    let isFinal: Bool

    init(_ result: SFSpeechRecognitionResult) {
      let best = result.bestTranscription
      words = best.formattedString
      hasMetadata = result.speechRecognitionMetadata != nil
      isFinal = result.isFinal

      if let start = best.segments.first?.timestamp, let last = best.segments.last,
        start < last.timestamp + last.duration
      {
        range = start..<(last.timestamp + last.duration)
      } else {
        range = nil
      }
    }
  }

  static func availability(for locale: Locale) -> DictationModel.Availability {
    guard let recognizer = SFSpeechRecognizer(locale: locale),
      SpeechRoute.matches(locale, recognizer.locale)
    else {
      return .unsupported
    }

    guard recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
      return .unavailable
    }

    return .systemManaged(DictationModel(route: .legacy(recognizer.locale)))
  }

  @concurrent
  static func prepare(
    locale: Locale,
    requireExactMatch: Bool = false
  ) async throws -> SpeechPipeline {
    try Task.checkCancellation()
    let key = "NSSpeechRecognitionUsageDescription"
    guard let reason = Bundle.main.object(forInfoDictionaryKey: key) as? String,
      !reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      throw SpeechFailure.unavailable
    }

    guard let recognizer = SFSpeechRecognizer(locale: locale),
      !requireExactMatch || recognizer.locale == locale
    else {
      throw SpeechFailure.unavailable
    }

    try await authorize(
      requested: locale,
      recognized: recognizer.locale,
      supportsOnDevice: recognizer.supportsOnDeviceRecognition
    ) {
      await withCheckedContinuation { continuation in
        SFSpeechRecognizer.requestAuthorization { status in
          continuation.resume(returning: status == .authorized)
        }
      }
    }

    let engine = try LegacySpeech(recognizer: recognizer)
    return SpeechPipeline { samples, progress in
      try await engine.run(samples, progress: progress)
    }
  }

  static func authorize(
    requested: Locale,
    recognized: Locale,
    supportsOnDevice: Bool,
    requestAccess: () async -> Bool
  ) async throws {
    // A recognizer can fall back to another region or even the keyboard's language.
    // Allow regional variants, but never silently switch languages or writing systems.
    guard supportsOnDevice, SpeechRoute.matches(requested, recognized) else {
      throw SpeechFailure.unavailable
    }

    try Task.checkCancellation()
    let authorized = await requestAccess()
    try Task.checkCancellation()

    guard authorized else {
      throw SpeechFailure.accessDenied
    }
  }

  private init(recognizer: sending SFSpeechRecognizer) throws {
    guard recognizer.isAvailable, recognizer.supportsOnDeviceRecognition else {
      throw SpeechFailure.unavailable
    }

    self.recognizer = recognizer

    request.requiresOnDeviceRecognition = true
    request.shouldReportPartialResults = true
    request.addsPunctuation = true
  }
}

// MARK: - Recognition

extension LegacySpeech {
  private typealias Results = AsyncThrowingStream<Result, Error>

  private func run(_ samples: SpeechPipeline.Samples, progress: SpeechProgress) async throws {
    let (results, output) = Results.makeStream()
    let task = recognizer.recognitionTask(with: request) { @Sendable result, error in
      if let result {
        output.yield(Result(result))
      }

      if let error {
        output.finish(throwing: Self.failure(error))
      } else if result?.isFinal == true {
        output.finish()
      }
    }

    defer {
      task.cancel()
    }

    await progress.ready()
    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        try await self.feed(samples)
      }

      group.addTask {
        try await self.collect(results, progress: progress)
      }

      // Stop feeding audio as soon as the recognizer fails, even before pause.
      while try await group.next() != nil {
        try Task.checkCancellation()
      }
    }
  }

  private func feed(_ samples: SpeechPipeline.Samples) async throws {
    let format = try SpeechSamples.format()
    for await chunk in samples {
      try Task.checkCancellation()
      request.append(try SpeechSamples.buffer(chunk, format: format))
    }

    try Task.checkCancellation()
    endedInput = true
    request.endAudio()
  }

  private func collect(_ results: Results, progress: SpeechProgress) async throws {
    var transcript = LegacyTranscript()
    for try await result in results {
      try Task.checkCancellation()
      let endedEarly = result.isFinal && !endedInput
      transcript.update(
        result.words,
        range: result.range,
        hasMetadata: result.hasMetadata,
        isFinal: result.isFinal
      )
      await progress.update(transcript.text)

      if endedEarly {
        throw SpeechFailure.failed
      }
    }

    guard endedInput, transcript.isConclusive else {
      throw SpeechFailure.failed
    }
  }

  /// Speech lists these task errors by domain and number without corresponding enum cases.
  private static func failure(_ error: any Error) -> DictationError? {
    let error = error as NSError
    switch (error.domain, error.code) {
    case ("kLSRErrorDomain", 102):
      return .modelNotInstalled
    case ("kLSRErrorDomain", 201):
      return .recognitionUnavailable
    case ("kAFAssistantErrorDomain", 1700):
      return .recognitionAccessDenied
    case ("kAFAssistantErrorDomain", 1110):
      return nil
    default:
      return .recognitionFailed
    }
  }
}
