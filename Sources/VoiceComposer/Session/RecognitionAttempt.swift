import Foundation

/// Follows the recognition of one take and gives up when its last words never arrive.
/// The time spent downloading a speech model doesn't count.
@MainActor
final class RecognitionAttempt {
  private let speech: SpeechPipeline
  private let timeLimit: @Sendable () async throws -> Void
  private let onUpdate: (RecognitionUpdate) -> Void
  private var results: Task<Void, Never>?
  private var timeout: Task<Void, Never>?
  private var audioEnded = false
  private var awaitsModel = false

  init(
    speech: SpeechPipeline,
    timeLimit: @escaping @Sendable () async throws -> Void = {
      try await Task.sleep(for: .seconds(8))
    },
    onUpdate: @escaping (RecognitionUpdate) -> Void
  ) {
    self.speech = speech
    self.timeLimit = timeLimit
    self.onUpdate = onUpdate
    listen()
  }

  /// The take has delivered all of its audio.
  func finish() {
    guard results != nil else {
      return
    }

    speech.finish()
    audioEnded = true
    updateTimeout()
  }

  func cancel() {
    timeout?.cancel()
    results?.cancel()
    speech.cancel()
    timeout = nil
    results = nil
  }
}

// MARK: - Results

extension RecognitionAttempt {
  private func listen() {
    results = Task { [weak self, events = speech.events] in
      for await event in events {
        guard !Task.isCancelled else {
          break
        }

        self?.receive(event)
      }
    }
  }

  private func receive(_ event: SpeechEvent) {
    if case .downloadingModel = event {
      awaitsModel = true
    } else {
      awaitsModel = false
    }

    updateTimeout()

    switch event {
    case .downloadingModel(let percent):
      onUpdate(.downloadingModel(percent: percent))
    case .ready:
      onUpdate(.ready)
    case .partial(let text):
      onUpdate(.partial(text))
    case .final(let text):
      cancel()
      onUpdate(.final(text))
    case .failed(let text):
      cancel()
      onUpdate(.failed(text))
    }
  }

  private func updateTimeout() {
    guard audioEnded, !awaitsModel else {
      timeout?.cancel()
      timeout = nil
      return
    }

    guard timeout == nil else {
      return
    }

    timeout = Task { [weak self, timeLimit] in
      try? await timeLimit()
      guard !Task.isCancelled else {
        return
      }

      self?.cancel()
      self?.onUpdate(.timedOut)
    }
  }
}
