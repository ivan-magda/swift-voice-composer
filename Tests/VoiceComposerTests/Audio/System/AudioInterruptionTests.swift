import Foundation
import Testing

@testable import VoiceComposer

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension AudioCaptureTests {
  @Test(.timeLimit(.minutes(1)))
  func interruptionDuringSpeechSetupReleasesTheInput() async throws {
    // given
    let audio = DraftAudio()
    let (interruptions, signal) = AsyncStream<Bool>.makeStream()
    try audio.reserveInput {
      signal.yield(true)
    }

    // when
    Self.interrupt()
    let interrupted = await interruptions.first { @Sendable _ in true }

    // then
    #expect(interrupted == true)
    let other = DraftAudio()
    try other.reserveInput()
    defer { other.pause() }

    let denied = AudioSessionManagement.manual { _ in nil }
    await #expect(throws: VoiceComposerError.recordingInterrupted) {
      try await audio.start(maximumDuration: 1, management: denied) { _ in }
    }
  }

  @Test(.timeLimit(.minutes(1)))
  func interruptionWhileAwaitingHostAuthorizationReportsTheCause() async throws {
    // given
    let audio = DraftAudio()
    try audio.reserveInput {
      Issue.record("Speech setup has already finished")
    }

    let (replies, reply) = AsyncStream<Bool>.makeStream()
    defer { reply.finish() }
    let suspended = AudioSessionManagement.manual { _ in
      Self.interrupt()
      _ = await replies.first { @Sendable _ in true }
      return nil
    }

    // when
    let start = Task {
      try await audio.start(maximumDuration: 1, management: suspended) { _ in
        Issue.record("An interrupted start must not deliver samples")
      }
    }

    // then
    await #expect(throws: VoiceComposerError.recordingInterrupted) {
      try await start.value
    }
  }

  @Test
  func hidingTheWindowWhilePreparingExplainsWhyNothingWasRecorded() throws {
    // given
    let session = VoiceComposerSession()
    var configuration = VoiceComposerConfiguration()
    configuration.submissionMode = .audioOnly
    configuration.audioSessionManagement = .manual { _ in nil }
    session.send(.configure(configuration))
    session.send(.action(.capture(.start)))
    try #require(session.phase == .preparing)

    // when
    session.interruptCapture()

    // then
    #expect(session.phase == .idle)
    #expect(session.state.notice == .failure(.recordingInterrupted))
  }
}

// MARK: - System events

extension AudioCaptureTests {
  private static func interrupt() {
    #if os(macOS)
      NSWorkspace.shared.notificationCenter.post(
        name: NSWorkspace.willSleepNotification,
        object: nil
      )
    #else
      NotificationCenter.default.post(
        name: UIApplication.didEnterBackgroundNotification,
        object: nil
      )
    #endif
  }
}
