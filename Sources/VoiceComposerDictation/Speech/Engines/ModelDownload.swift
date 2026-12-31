import Foundation

extension SpeechProgress {
  func followDownload(
    of progress: Progress,
    pace: @escaping @Sendable () async throws -> Void = {
      try await Task.sleep(for: .milliseconds(300))
    },
    install: @Sendable () async throws -> Void
  ) async throws {
    try await ModelDownload.follow(progress, pace: pace, install: install) { percent in
      await self.downloadingModel(percent: percent)
    }

    downloadingModel(percent: 100)
  }
}

enum ModelDownload {
  /// Each caller reports completion only after its own installation checks succeed.
  static func follow(
    _ progress: Progress,
    pace: @escaping @Sendable () async throws -> Void = {
      try await Task.sleep(for: .milliseconds(300))
    },
    install: @Sendable () async throws -> Void,
    report: @escaping @Sendable (Int) async -> Void
  ) async throws {
    try Task.checkCancellation()
    await report(0)
    try Task.checkCancellation()

    try await withThrowingTaskGroup(of: Void.self) { group in
      group.addTask {
        var reported = 0

        while true {
          try await pace()
          try Task.checkCancellation()

          let percent = min(99, Int(progress.fractionCompleted * 100))
          if percent > reported {
            reported = percent
            await report(percent)
          }
        }
      }

      try await install()
      group.cancelAll()
    }
    try Task.checkCancellation()
  }
}
