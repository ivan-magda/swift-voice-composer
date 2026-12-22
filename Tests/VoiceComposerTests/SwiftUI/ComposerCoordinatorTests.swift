import SwiftUI
import Testing

@testable import VoiceComposer

@MainActor
struct ComposerCoordinatorTests {
  @Test
  func editingAfterBindingTruncationStillUpdatesTheHost() async {
    // given
    var draft = "12345"
    let binding = Binding(
      get: { draft },
      set: { draft = String($0.prefix(5)) }
    )
    let coordinator = ComposerCoordinator { _ in }
    let container = ComposerContainer()
    let view = VoiceComposerView(overlayContainer: container)
    view.delegate = coordinator
    coordinator.update(view, text: binding, onError: nil) { _ in }
    await coordinator.pendingTextUpdate?.value

    // when
    view.text = "123456"
    coordinator.voiceComposerViewDidChangeText(view)
    await coordinator.pendingTextUpdate?.value
    #expect(view.text == "12345")
    view.text = "ABC"
    coordinator.voiceComposerViewDidChangeText(view)

    // then
    #expect(draft == "ABC")
  }

  @Test
  func delayedSubmissionUsesTheHandlerCapturedBeforeExport() async throws {
    // given
    var recipients: [String] = []
    let coordinator = ComposerCoordinator { _ in
      recipients.append("First")
    }
    let view = VoiceComposerView(overlayContainer: ComposerContainer())
    let firstSubmit = coordinator.submissionHandler()

    // when
    coordinator.update(view, text: nil, onError: nil) { _ in
      recipients.append("Second")
    }
    let secondSubmit = coordinator.submissionHandler()

    try await firstSubmit(.text("Before"))
    try await secondSubmit(.text("After"))

    // then
    #expect(recipients == ["First", "Second"])
  }

  @Test
  func clearingAcceptedTextPreservesANewerBindingWriteBeforeSwiftUIUpdates() async {
    // given
    var draft = "Accepted"
    let text = Binding(
      get: { draft },
      set: { draft = $0 }
    )
    let coordinator = ComposerCoordinator { _ in }
    let view = VoiceComposerView(overlayContainer: ComposerContainer())
    view.delegate = coordinator
    coordinator.update(view, text: text, onError: nil) { _ in }
    await coordinator.pendingTextUpdate?.value

    // when
    draft = "Next draft"
    view.text = ""
    coordinator.voiceComposerViewDidChangeText(view)
    coordinator.update(view, text: text, onError: nil) { _ in }
    await coordinator.pendingTextUpdate?.value

    // then
    #expect(draft == "Next draft")
    #expect(view.text == "Next draft")
  }

  @Test(arguments: [
    ("Accepted", ""),
    ("Next draft", "Next draft"),
  ])
  func detachedAcceptanceClearsOnlyItsOwnBinding(
    _ currentValue: String,
    expected: String
  ) async throws {
    // given
    var draft = "Accepted"
    let text = Binding(
      get: { draft },
      set: { draft = $0 }
    )
    let session = VoiceComposerSession()
    let coordinator = ComposerCoordinator { _ in }
    let view = VoiceComposerView(overlayContainer: ComposerContainer(), session: session)
    view.delegate = coordinator
    coordinator.update(view, text: text, onError: nil) { _ in }
    await coordinator.pendingTextUpdate?.value
    let submit = coordinator.submissionHandler()

    // when
    if let observer = session.observer {
      session.detach(observer)
    }
    draft = currentValue
    try await submit(.text("Accepted"))

    // then
    #expect(draft == expected)
  }
}
