import Foundation

enum SpeechEvent: Equatable, Sendable {
  case downloadingModel(percent: Int)
  case ready
  case partial(String)
  case final(String, detectedLocale: Locale? = nil)
  case failed(String, DictationError)
}

package enum SpeechFailure: Error {
  case unavailable
  case accessDenied
  case failed
}

/// One recording segment. The recorder never waits for model installation or recognition.
package final class SpeechPipeline: Sendable {
  typealias Samples = AsyncStream<[Float]>

  let events: AsyncStream<SpeechEvent>

  private let input: Samples.Continuation
  private let output: AsyncStream<SpeechEvent>.Continuation
  private let worker: Task<Void, Never>

  init(transcribe: @escaping @Sendable (Samples, SpeechProgress) async throws -> Void) {
    // Everything said while the model downloads waits here. The recording limit bounds it.
    let (samples, input) = Samples.makeStream()
    let (events, output) = AsyncStream.makeStream(
      of: SpeechEvent.self,
      bufferingPolicy: .bufferingNewest(4)
    )
    self.input = input
    self.events = events
    self.output = output

    worker = Task { @concurrent in
      let progress = SpeechProgress(output: output)
      defer {
        input.finish()
        output.finish()
      }

      do {
        try Task.checkCancellation()
        try await transcribe(samples, progress)
        try Task.checkCancellation()
        output.yield(await progress.result)
      } catch {
        if !Task.isCancelled {
          let failure = DictationError(speechError: error)
          output.yield(.failed(await progress.text, failure))
        }
      }
    }
  }

  deinit {
    cancel()
  }

  package func append(_ samples: [Float]) {
    guard !samples.isEmpty else {
      return
    }

    input.yield(samples)
  }

  func finish() {
    input.finish()
  }

  package func cancel() {
    output.finish()
    worker.cancel()
    input.finish()
  }
}

actor SpeechProgress {
  private let output: AsyncStream<SpeechEvent>.Continuation
  private(set) var text = ""
  private var detectedLocale: Locale?

  var result: SpeechEvent {
    .final(text, detectedLocale: detectedLocale)
  }

  init(output: AsyncStream<SpeechEvent>.Continuation) {
    self.output = output
  }

  func detected(_ locale: Locale) {
    detectedLocale = locale
  }

  /// Lasts until the recognizer is ready.
  nonisolated func downloadingModel(percent: Int) {
    output.yield(.downloadingModel(percent: percent))
  }

  func ready() {
    output.yield(.ready)
  }

  func update(_ text: String) {
    guard self.text != text else {
      return
    }

    self.text = text
    output.yield(.partial(text))
  }
}
