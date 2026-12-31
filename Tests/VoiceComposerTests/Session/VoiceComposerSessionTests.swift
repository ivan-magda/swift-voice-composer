import Foundation
import Testing

@testable import VoiceComposer

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct VoiceComposerSessionTests {
  @Test func staleDetachCannotPauseTheReplacement() throws {
    // given
    let media = MediaScript()
    let session = VoiceComposerSession(media: media)
    let first = Panel()
    let replacement = Panel()
    session.attach(first, configuration: .init())
    session.attach(replacement, configuration: .init())
    session.send(.action(.capture(.start)))

    // when
    session.detach(first)
    #expect(session.phase == .recording)
    session.detach(replacement)

    // then
    #expect(session.phase == .reviewing)
    #expect(session.hasDraft)
    #expect(session.state.offersPlayback)
    #expect(!session.state.canSubmit(.text))
  }

  @Test func submissionProtectsLeaseAndRejectsConcurrentActions() async throws {
    // given
    let media = MediaScript()
    let session = VoiceComposerSession(media: media)
    let panel = Panel()
    session.attach(panel, configuration: .init())
    session.send(.action(.capture(.start)))
    session.pause()
    let (deliveries, receiver) = AsyncStream.makeStream(of: VoiceComposerOutput.self)
    let (responses, release) = AsyncStream.makeStream(of: Bool.self)
    let handler: SubmissionHandler = { output in
      receiver.yield(output)
      for await accepted in responses {
        if !accepted {
          throw CancellationError()
        }

        break
      }
    }

    // when
    session.send(.action(.submit(.audio, handler: handler)))
    session.send(.action(.submit(.audio, handler: handler)))
    session.discard()
    session.detach(panel)

    var iterator = deliveries.makeAsyncIterator()
    let delivered = await iterator.next()
    #expect(delivered == .audio(MediaScript.file))
    #expect(media.lease != nil)
    #expect(session.phase == .submitting)
    #expect(media.exportCount == 1)

    session.attach(panel, configuration: .init())
    release.yield(false)
    try await panel.waitFor(.reviewing, in: session, notice: .rejected)

    // then
    #expect(media.lease == nil)
    #expect(panel.errors.isEmpty)
    #expect(session.state.canSubmit(.audio))
    session.send(.action(.submit(.audio, handler: handler)))
    _ = await iterator.next()
    release.yield(true)
    try await panel.waitFor(.idle, in: session)
    #expect(!session.hasDraft)
    #expect(media.lease == nil)
  }

  @Test func exportFailureSkipsReceiverAndKeepsRecording() async throws {
    // given
    let media = MediaScript()
    media.failExport = true
    let session = VoiceComposerSession(media: media)
    let panel = Panel()
    session.attach(panel, configuration: .init())
    session.send(.action(.capture(.start)))
    session.pause()

    // when
    session.send(.action(.submit(.audio) { _ in Issue.record("Unexpected submission") }))
    try await panel.waitFor(.reviewing, in: session, notice: .failure(.exportFailed))

    // then
    #expect(panel.errors == [.exportFailed])
    #expect(session.state.offersPlayback)
    #expect(session.state.canSubmit(.audio))
  }

  @Test func theLossOfTheRecordingIsExplainedOnce() throws {
    // given
    let name = "VoiceComposerSessionTests.explanation"
    let defaults = try #require(UserDefaults(suiteName: name))
    defaults.removePersistentDomain(forName: name)
    defer { defaults.removePersistentDomain(forName: name) }

    // when
    let first = try statusesInTheEditor(defaults: defaults)
    let next = try statusesInTheEditor(defaults: defaults)

    // then
    #expect(first == [.warning, .warning])
    #expect(next == [nil, nil])
  }

  /// Right after the editor opens and after another event during the same visit.
  private func statusesInTheEditor(defaults: UserDefaults) throws -> [ComposerLabel?] {
    let session = VoiceComposerSession(media: MediaScript(), defaults: defaults)
    let panel = Panel()
    session.attach(panel, configuration: .init())
    session.send(.action(.capture(.start)))
    let id = try #require(session.state.voice?.attempt)
    session.pause()
    session.send(.recognized(attempt: id, update: .final("At seven.")))
    session.send(.transcriptVisible(attempt: id))

    session.send(.action(.editor(.openEditor(offset: 0))))
    let opened = session.state.status
    session.send(.configure(.init()))
    return [opened, session.state.status]
  }
}

// MARK: - Scripted services

@MainActor
final class MediaScript: ComposerMedia {
  nonisolated static let file = VoiceRecording(
    fileURL: URL(fileURLWithPath: "/example.m4a"),
    duration: 2
  )

  final class Lease: RecordingLease {
    let recording = MediaScript.file
  }

  var emit: ((ComposerEvent) -> Void)?
  var failExport = false
  var proofreading: DraftProofreading?
  var offersEnhancement = false
  var exportCount = 0
  weak var lease: Lease?
  private var recording: UUID?

  func start(id: UUID, configuration: VoiceComposerConfiguration) {
    recording = id
    emit?(.action(.capture(.started(attempt: id, recognition: .listening))))
  }

  func pause() {
    guard let id = recording else {
      return
    }

    recording = nil
    emit?(.action(.capture(.stopped(attempt: id))))
    emit?(.audioReady(attempt: id, duration: 2, complete: true, error: nil))
  }

  func export() async throws -> any RecordingLease {
    guard !failExport else {
      throw VoiceComposerError.exportFailed
    }

    exportCount += 1
    let file = Lease()
    lease = file
    return file
  }

  func discard() {}
  func revokeAccess() {}
  func interruptCapture() {}
  func play(id: UUID, from position: TimeInterval, management: AudioSessionManagement) {}
  func stopPlayback() {}

  func supportsEnhancement(_ configuration: VoiceComposerConfiguration) -> Bool {
    offersEnhancement
  }

  func improve(_ text: String, configuration: VoiceComposerConfiguration) async throws -> String {
    throw VoiceComposerError.enhancementFailed
  }
}

@MainActor
final class Panel: ComposerObserver {
  private let updates = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
  var errors: [VoiceComposerError] = []

  func waitFor(
    _ phase: VoiceComposerPhase,
    in session: VoiceComposerSession,
    notice: ComposerNotice? = nil
  ) async throws {
    for await _ in updates.stream {
      if session.phase == phase && session.state.notice == notice {
        return
      }

      try Task.checkCancellation()
    }
  }

  func relinquishPanel() {}

  func render() {
    updates.continuation.yield()
  }

  func textDidChange(_ text: String) {}

  func report(_ error: VoiceComposerError) {
    errors.append(error)
  }
}
