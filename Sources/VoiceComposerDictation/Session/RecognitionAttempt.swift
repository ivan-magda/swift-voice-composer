import Foundation

package enum RecognitionUpdate {
  case downloadingModel(percent: Int)
  case ready
  case partial(String)
  case final(String, detectedLocale: Locale? = nil)
  case failed(String, DictationError)
  case timedOut
}

/// Follows the recognition of one take and gives up when its last words never arrive.
/// The time spent downloading a speech model doesn't count, and every new word renews the limit.
@MainActor
package final class RecognitionAttempt {
  private let speech: SpeechPipeline
  private let timeLimit: @Sendable () async throws -> Void
  private let onUpdate: (RecognitionUpdate) -> Void
  private var results: Task<Void, Never>?
  private var timeout: Task<Void, Never>?
  private var audioEnded = false
  private var awaitsModel = false

  package init(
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
  package func finish() {
    guard results != nil else {
      return
    }

    speech.finish()
    audioEnded = true
    updateTimeout()
  }

  package func cancel() {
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
    case .final(let text, let locale):
      cancel()
      onUpdate(.final(text, detectedLocale: locale))
    case .failed(let text, let error):
      cancel()
      onUpdate(.failed(text, error))
    }
  }

  private func updateTimeout() {
    timeout?.cancel()
    timeout = nil

    guard audioEnded, !awaitsModel else {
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
