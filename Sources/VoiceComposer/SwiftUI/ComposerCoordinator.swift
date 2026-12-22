import SwiftUI

@MainActor
final class ComposerCoordinator: VoiceComposerViewDelegate, ComposerSubmissionSource {
  private(set) var pendingTextUpdate: Task<Void, Never>?
  private weak var session: VoiceComposerSession?
  private var text: Binding<String>?
  private var lastText: String?
  private var onError: (@MainActor (VoiceComposerError) -> Void)?
  private var onSubmit: SubmissionHandler

  init(onSubmit: @escaping SubmissionHandler) {
    self.onSubmit = onSubmit
  }

  func update(
    _ view: VoiceComposerView,
    text: Binding<String>?,
    onError: (@MainActor (VoiceComposerError) -> Void)?,
    onSubmit: @escaping SubmissionHandler
  ) {
    session = view.session
    self.onError = onError
    self.onSubmit = onSubmit
    self.text = text

    pendingTextUpdate?.cancel()
    guard let incoming = text?.wrappedValue else {
      lastText = nil
      return
    }
    guard incoming != lastText else {
      return
    }

    // Applying text can publish a new session phase. Finish the current
    // SwiftUI update before writing, then verify the binding is still current.
    pendingTextUpdate = Task { @MainActor [weak self, weak view] in
      guard !Task.isCancelled, let self, let view, view.delegate === self,
        self.text?.wrappedValue == incoming
      else {
        return
      }

      lastText = incoming
      view.text = incoming
    }
  }

  func voiceComposerViewDidChangeText(_ view: VoiceComposerView) {
    // An accept handler may already have written the next draft before SwiftUI
    // delivers its update. Clearing the old draft must not overwrite that write.
    guard let text, text.wrappedValue == lastText, view.text != lastText else {
      return
    }

    let proposed = view.text
    lastText = proposed
    text.wrappedValue = proposed

    // A binding may normalize input without invalidating its enclosing SwiftUI view.
    let accepted = text.wrappedValue
    if accepted != proposed {
      lastText = accepted
      view.text = accepted
    }
  }

  func voiceComposerView(_ view: VoiceComposerView, didEncounter error: VoiceComposerError) {
    onError?(error)
  }

  func voiceComposerView(
    _ view: VoiceComposerView,
    submit output: VoiceComposerOutput
  ) async throws {
    let submit = submissionHandler()
    try await submit(output)
  }

  func submissionHandler() -> SubmissionHandler {
    // Capture the function before export. A later update can replace onSubmit.
    let accept = onSubmit
    guard let session, let text, let lastText, !lastText.isEmpty,
      session.state.syncedText == lastText
    else {
      return accept
    }

    return { output in
      try await accept(output)

      // An attached panel handles cleanup through its delegate. A detached
      // document may still own a binding to the draft it just accepted.
      guard session.observer == nil, session.state.externalText == nil,
        text.wrappedValue == lastText
      else {
        return
      }

      text.wrappedValue = ""
    }
  }
}
