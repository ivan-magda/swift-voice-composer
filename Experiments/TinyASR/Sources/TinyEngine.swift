import CTinyASR
import Foundation

@testable import VoiceComposerDictation

final class TinyEngine: Sendable {
  private let model: Model
  private let detector: LanguageDetector?

  init(directory: URL, detectLanguage: Bool) throws {
    let vad = directory.appending(path: "silero_vad.onnx")
    model = try Model(asrURL: directory.appending(path: "en-ru-uk.tzf"), vadURL: vad)

    if detectLanguage {
      detector = try LanguageDetector(url: directory.appending(path: "tinylid.bin"), vad: vad)
    } else {
      detector = nil
    }
  }

  func pipeline(
    language: String,
    onLanguage: @escaping @MainActor @Sendable (String?) -> Void
  ) -> SpeechPipeline {
    SpeechPipeline { [model, detector] input, progress in
      var stream = try model.makeStreamingRecognizer(language: language)
      let converter = try TinyConverter()
      var transcript = TinyTranscript()
      var prefix: [Float] = []
      var pending = detector
      var chunks = input.makeAsyncIterator()
      await progress.ready()

      while true {
        let chunk = await chunks.next()
        try Task.checkCancellation()

        // A nil chunk drains the resampler before the final language decision and finish.
        var samples = try converter.convert(chunk)
        if let detector = pending {
          prefix += samples
          if prefix.count >= 3 * 16_000 || chunk == nil {
            let choice = try await detector.identify(prefix)
            try Task.checkCancellation()
            if let choice, choice != language {
              stream = try model.makeStreamingRecognizer(language: choice)
              transcript = TinyTranscript()
              samples = prefix
            }

            pending = nil
            prefix = []
            await onLanguage(choice)
          }
        }

        let events = try stream.push(samples)
        await progress.update(transcript.apply(events))
        if chunk == nil {
          break
        }
      }

      try Task.checkCancellation()
      await progress.update(transcript.apply(try stream.finish()))
    }
  }

  func transcribeFile(_ samples: [Float], language: String) throws -> String {
    let file = try model.makeFileRecognizer(language: language)
    var words = try file.push(samples)
    try Task.checkCancellation()
    words += try file.finish()
    return Word.render(words)
  }
}

// MARK: - Transcript revisions

private struct TinyTranscript {
  private var committed: [Word] = []
  private var partial: [Word] = []

  mutating func apply(_ events: [RecognitionEvent]) -> String {
    for event in events {
      switch event.type {
      case "commit":
        committed += event.words ?? []
        partial = []
      case "replace":
        committed = event.words ?? []
        partial = []
      case "partial":
        partial = (event.open ?? []) + (event.tail ?? [])
      default:
        break
      }
    }

    return Word.render(committed + partial)
  }
}

// MARK: - TinyLID

private actor LanguageDetector {
  private let handle: OpaquePointer

  init(url: URL, vad: URL) throws {
    let model = [UInt8](try Data(contentsOf: url))
    let voiceActivity = [UInt8](try Data(contentsOf: vad))
    guard let pointer = tinylid_load(model, model.count) else {
      throw TinyASRError.native("Could not load TinyLID.")
    }

    guard tinylid_set_vad(pointer, voiceActivity, voiceActivity.count) == 0 else {
      tinylid_free(pointer)
      throw TinyASRError.native("Could not configure Silero VAD for TinyLID.")
    }

    handle = pointer
  }

  isolated deinit {
    tinylid_free(handle)
  }

  func identify(_ samples: [Float]) throws -> String? {
    guard !samples.isEmpty else {
      return nil
    }

    var code = [CChar](repeating: 0, count: 32)
    var probability: Float = 0
    let status = tinylid_detect(
      handle,
      samples,
      samples.count,
      "en,ru,uk",
      &code,
      code.count,
      &probability
    )

    guard status >= 0 else {
      throw TinyASRError.native("TinyLID failed to identify the language.")
    }

    guard status == 1, probability >= 0.6 else {
      return nil
    }

    let bytes = code.prefix { $0 != 0 }.map(UInt8.init(bitPattern:))
    return String(bytes: bytes, encoding: .utf8)
  }
}
