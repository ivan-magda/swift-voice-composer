import Combine
import SwiftUI
import Testing

@testable import VoiceComposer

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DraftIsolationTests {
  @Test
  func switchingChatsStopsCaptureAndKeepsLaterWordsAndAudioWithTheirOwner() async throws {
    // given
    let first = Conversation()
    let second = Conversation(draft: "Other draft")
    let host = ConversationHost(conversation: first)
    defer { withExtendedLifetime(host) {} }

    let original = try host.panel()
    original.act(.capture(.start))
    let attempt = try #require(first.session.state.voice?.attempt)
    first.session.send(.recognized(attempt: attempt, update: .partial("At seven")))

    // when
    let next = try host.show(second)
    await host.applyBinding(to: next)
    first.session.send(.recognized(attempt: attempt, update: .final("At seven by the station.")))
    original.confirm(.audio)

    // then
    #expect(first.session.observer == nil)
    #expect(first.session.phase == .reviewing)
    #expect(second.session.state.voice == nil)
    #expect(next.text == "Other draft")

    let restored = try host.show(first)
    #expect(first.session.state.offersPlayback)
    #expect(first.session.state.voice?.transcript == "At seven by the station.")

    restored.act(.select(.audio))
    restored.confirm(.audio)
    try #require(first.session.phase == .submitting)

    _ = try host.show(second)
    let accepted = try await first.receipt()
    #expect(accepted == .audio(MediaScript.file))
    #expect(second.draft == "Other draft")
    #expect(!first.session.hasDraft)
  }

  @Test(arguments: [
    (true, ""),
    (false, "Same text"),
  ])
  func acceptanceClearsOnlyTheSubmittedDraftEvenOnImmediateReturn(
    returnBeforeAcceptance: Bool,
    visibleText: String
  ) async throws {
    // given
    let first = Conversation(draft: "Same text")
    let second = Conversation(draft: "Same text")
    let host = ConversationHost(conversation: first)
    defer { withExtendedLifetime(host) {} }
    let original = try host.panel()
    await host.applyBinding(to: original)

    // when
    original.confirm(.text)
    try #require(first.session.phase == .submitting)
    _ = try host.show(second)
    if returnBeforeAcceptance {
      _ = try host.show(first)
    }

    let accepted = try await first.receipt()
    let visible = try host.panel()
    await host.applyBinding(to: visible)

    // then
    #expect(accepted == .text("Same text"))
    #expect(first.draft.isEmpty)
    #expect(!first.session.hasDraft)
    #expect(second.draft == "Same text")
    #expect(visible.text == visibleText)
  }

  @Test(arguments: [
    ("Try again", MessageFormat.text),
    ("", .audio),
  ])
  func rejectionWhileDetachedPreservesBothTheRetryAndTheNextExternalDraft(
    ordinaryText: String,
    format: MessageFormat
  ) async throws {
    // given
    let first = Conversation(draft: ordinaryText)
    let second = Conversation(draft: "Different chat")
    let host = ConversationHost(conversation: first)
    defer { withExtendedLifetime(host) {} }
    let original = try host.panel()
    await host.applyBinding(to: original)
    first.reject = true
    if format == .audio {
      original.act(.capture(.start))
      first.session.pause()
      original.act(.select(.audio))
    }

    // when
    original.confirm(format)
    try #require(first.session.phase == .submitting)

    let otherPanel = try host.show(second)
    first.draft = "Write next"
    _ = try await first.receipt()
    await host.applyBinding(to: otherPanel)
    #expect(first.session.state.externalText == "Write next")

    let restored = try host.show(first)
    await host.applyBinding(to: restored)

    // then
    #expect(first.session.state.notice == .rejected)
    #expect(first.session.state.canSubmit(format))
    #expect(restored.text == ordinaryText)
    #expect(first.draft == "Write next")
    #expect(second.draft == "Different chat")
    #expect(second.session.state.syncedText == "Different chat")

    first.session.discard()
    #expect(restored.text == "Write next")
  }
}

// MARK: - Two documents in a single SwiftUI detail view

@MainActor
private final class Conversation: ObservableObject {
  let session = VoiceComposerSession(media: MediaScript())
  @Published var draft: String
  var reject = false

  private let attempts = AsyncStream.makeStream(of: VoiceComposerOutput.self)

  init(draft: String = "") {
    self.draft = draft
  }

  func accept(_ output: VoiceComposerOutput) async throws {
    attempts.continuation.yield(output)
    if reject {
      throw CancellationError()
    }
  }

  func receipt() async throws -> VoiceComposerOutput {
    var iterator = attempts.stream.makeAsyncIterator()
    return try #require(await iterator.next())
  }
}

private struct ConversationScreen: View {
  @ObservedObject var conversation: Conversation

  var body: some View {
    Color.clear.voiceComposer(
      text: $conversation.draft,
      session: conversation.session,
      onSubmit: conversation.accept
    )
  }
}

@MainActor
private final class ConversationHost {
  #if os(macOS)
    private let window: NSWindow
    private let host: NSHostingView<ConversationScreen>
  #else
    private let window: UIWindow
    private let host: UIHostingController<ConversationScreen>
  #endif

  init(conversation: Conversation) {
    let frame = CGRect(x: 0, y: 0, width: 390, height: 620)
    let screen = ConversationScreen(conversation: conversation)

    #if os(macOS)
      _ = NSApplication.shared
      window = NSWindow(
        contentRect: frame,
        styleMask: .borderless,
        backing: .buffered,
        defer: false
      )
      host = NSHostingView(rootView: screen)
      window.contentView = host
    #else
      window = UIWindow(frame: frame)
      host = UIHostingController(rootView: screen)
      host.view.frame = frame
      window.addSubview(host.view)
      window.layoutIfNeeded()
    #endif
  }

  func show(_ conversation: Conversation) throws -> VoiceComposerView {
    host.rootView = ConversationScreen(conversation: conversation)
    return try panel()
  }

  func panel() throws -> VoiceComposerView {
    #if os(macOS)
      host.needsLayout = true
      host.layoutSubtreeIfNeeded()
    #else
      host.view.setNeedsLayout()
      host.view.layoutIfNeeded()
    #endif

    let session = host.rootView.conversation.session
    return try #require(session.observer as? VoiceComposerView)
  }

  func applyBinding(to panel: VoiceComposerView) async {
    let coordinator = panel.delegate as? ComposerCoordinator
    await coordinator?.pendingTextUpdate?.value
  }
}
