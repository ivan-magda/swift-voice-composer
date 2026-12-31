import Foundation
import Testing

@testable import VoiceComposerDictation

extension AudioCaptureTests {
  @Test(.timeLimit(.minutes(1)))
  func lateGrantIsReturnedWithoutReleasingTheNextOwner() async throws {
    // given
    let audio = DraftAudio()
    let (requests, requested) = AsyncStream<Void>.makeStream()
    let (leases, released) = AsyncStream<Int>.makeStream()
    let gate = GrantGate()
    let delayed = AudioSessionManagement.manual { _ in
      requested.yield()
      await gate.wait()
      return AudioSessionGrant { released.yield(1) }
    }

    let pending = Task {
      try await audio.start(maximumDuration: 1, management: delayed) { _ in
        Issue.record("Unexpected audio after cancellation")
      }
    }

    _ = await requests.first { @Sendable _ in true }

    // when
    audio.pause()
    let next = try AudioAccess(for: .play)
    defer { next.release() }
    gate.open()
    let returned = await leases.first { @Sendable _ in true }

    // then
    #expect(returned == 1)
    try next.checkOwnership()
    await #expect(throws: CancellationError.self) {
      try await pending.value
    }
  }

  @Test(.timeLimit(.minutes(1)))
  func hardwareShutdownDoesNotWaitForTheHostToFinishReleasing() async throws {
    // given
    let audio = try AudioAccess(for: .play)
    let (signals, unblock) = AsyncStream<Void>.makeStream()
    let (stops, stop) = AsyncStream<Bool>.makeStream()
    defer { unblock.finish() }
    try await audio.prepare(
      management: .manual { _ in
        AudioSessionGrant {
          _ = await signals.first { @Sendable _ in true }
        }
      },
      onInterruption: {}
    )

    // when
    audio.release()
    Task {
      await audio.shutdown?.value
      stop.yield(true)
    }

    // then
    let stopped = await stops.first { @Sendable _ in true }
    #expect(stopped == true)
  }

  @Test(.timeLimit(.minutes(1)))
  func audioShutdownReturnsEachGrantExactlyOnceBeforeTheNextActivation() async throws {
    // given
    let log = GrantLog()
    let (events, release) = AsyncStream<Void>.makeStream()
    let management = AudioSessionManagement.manual { _ in
      log.actions.append("granted")
      return AudioSessionGrant {
        log.actions.append("released")
        release.yield()
      }
    }

    // when
    let first = try AudioAccess(for: .play)
    try await first.prepare(management: management) {}
    first.release()
    first.release()

    let second = try AudioAccess(for: .play)
    try await second.prepare(management: management) {}
    second.release()

    var iterator = events.makeAsyncIterator()
    _ = await iterator.next()
    _ = await iterator.next()

    // then
    #expect(log.actions == ["granted", "released", "granted", "released"])
  }
}

// MARK: - Host ownership

@MainActor
private final class GrantLog {
  var actions: [String] = []
}

/// Simulates a host that finishes activation even after task cancellation.
@MainActor
private final class GrantGate {
  private var continuation: CheckedContinuation<Void, Never>?

  func wait() async {
    await withCheckedContinuation { continuation = $0 }
  }

  func open() {
    continuation?.resume()
    continuation = nil
  }
}
