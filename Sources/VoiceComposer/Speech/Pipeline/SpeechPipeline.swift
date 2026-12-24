enum SpeechEvent: Equatable, Sendable {
  case downloadingModel
  case ready
  case partial(String)
  case final(String)
  case failed(String)
}

enum SpeechFailure: Error {
  case unavailable
  case accessDenied
  case failed
}

/// One recording segment. The recorder never waits for model installation or recognition.
final class SpeechPipeline: Sendable {
  typealias Samples = AsyncThrowingStream<[Float], Error>

  let events: AsyncStream<SpeechEvent>

  private let input: Samples.Continuation
  private let output: AsyncStream<SpeechEvent>.Continuation
  private let worker: Task<Void, Never>

  init(transcribe: @escaping @Sendable (Samples, SpeechProgress) async throws -> Void) {
    let (samples, input) = Samples.makeStream(bufferingPolicy: .bufferingOldest(512))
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
        output.yield(.final(await progress.text))
      } catch {
        if !Task.isCancelled {
          output.yield(.failed(await progress.text))
        }
      }
    }
  }

  deinit {
    cancel()
  }

  func append(_ samples: [Float]) {
    guard !samples.isEmpty else {
      return
    }

    // A slow download may fill the queue. Never certify a transcript after dropping input.
    if case .dropped = input.yield(samples) {
      input.finish(throwing: SpeechFailure.failed)
    }
  }

  func finish() {
    input.finish()
  }

  func cancel() {
    output.finish()
    worker.cancel()
    input.finish()
  }
}

actor SpeechProgress {
  private let output: AsyncStream<SpeechEvent>.Continuation
  private(set) var text = ""

  init(output: AsyncStream<SpeechEvent>.Continuation) {
    self.output = output
  }

  /// Lasts until the recognizer is ready.
  func downloadingModel() {
    output.yield(.downloadingModel)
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
