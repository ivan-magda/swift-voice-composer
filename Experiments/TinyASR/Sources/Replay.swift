import Foundation

@testable import VoiceComposerDictation

enum ReplayError: Error {
  case invalidClip
  case conversionFailed
  case noClips
  case earlyCompletion
  case missingResult
}

enum Mode: String {
  case apple
  case tiny
  case auto
  case file
}

struct Measurement {
  let route: String
  let text: String
  let firstWord: Duration?
  let afterStop: Duration
}

@MainActor
final class Replay {
  private var route = ""
  private var stopped: ContinuousClock.Instant?

  func run(_ clip: Clip, mode: Mode, engine: TinyEngine?) async throws -> Measurement {
    if let engine {
      if mode == .file {
        return try await filePass(clip, engine: engine)
      }

      // Deliberately start every auto trial in Russian, even for English fixtures.
      route = mode == .auto ? "ru" : clip.language
      let pipeline = engine.pipeline(language: route) { language in
        self.route = language ?? "ru (fallback)"
      }
      return try await stream(clip.samples, to: pipeline)
    }

    let availability = await DictationModel.availability(for: clip.locale)
    switch availability {
    case .installed(let model), .systemManaged(let model):
      route = String(describing: model.route)
      let pipeline = try await model.prepare()
      return try await stream(clip.samples, to: pipeline)
    case .installationRequired, .installationPending:
      throw DictationError.modelNotInstalled
    case .unsupported:
      throw DictationError.unsupportedLocale
    case .unavailable:
      throw DictationError.recognitionUnavailable
    }
  }

  @concurrent
  private func filePass(_ clip: Clip, engine: TinyEngine) async throws -> Measurement {
    let converter = try TinyConverter()
    let samples = try converter.convert(clip.samples) + converter.convert(nil)
    let start = ContinuousClock.now
    let text = try engine.transcribeFile(samples, language: clip.language)
    return Measurement(
      route: clip.language,
      text: text,
      firstWord: nil,
      afterStop: start.duration(to: .now)
    )
  }
}

// MARK: - Real-time input

extension Replay {
  private func stream(_ samples: [Float], to pipeline: SpeechPipeline) async throws -> Measurement {
    let (updates, output) = AsyncStream<RecognitionUpdate>.makeStream()
    let attempt = RecognitionAttempt(speech: pipeline) { update in
      output.yield(update)
    }
    let start = ContinuousClock.now
    let feeder = Task {
      // Use absolute deadlines so scheduling overhead doesn't lengthen the recording.
      let batch = 2400
      for offset in stride(from: 0, to: samples.count, by: batch) {
        let end = min(samples.count, offset + batch)
        let deadline = start + Duration.seconds(Double(end) / 24_000)
        try await Task.sleep(until: deadline, clock: .continuous)
        try Task.checkCancellation()
        pipeline.append(Array(samples[offset..<end]))
      }

      stopped = .now
      attempt.finish()
    }
    defer {
      feeder.cancel()
      attempt.cancel()
      output.finish()
    }

    var firstWord: Duration?
    for await update in updates {
      let now = ContinuousClock.now
      switch update {
      case .partial(let text), .final(let text, _):
        if firstWord == nil, !text.isEmpty {
          firstWord = start.duration(to: now)
        }

        if case .final = update {
          guard let stopped else {
            throw ReplayError.earlyCompletion
          }

          return Measurement(
            route: route,
            text: text,
            firstWord: firstWord,
            afterStop: stopped.duration(to: now)
          )
        }
      case .failed(_, let error):
        throw error
      case .timedOut:
        throw DictationError.recognitionTimedOut
      case .ready, .downloadingModel:
        continue
      }
    }

    throw ReplayError.missingResult
  }
}
