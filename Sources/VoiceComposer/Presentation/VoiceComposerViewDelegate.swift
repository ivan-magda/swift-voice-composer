import Foundation

/// Receives results, text changes and errors from a composer view.
///
/// Only ``voiceComposerView(_:submit:)`` is required. All methods run on the main actor.
@MainActor
public protocol VoiceComposerViewDelegate: AnyObject {
  /// Accepts the result that the user chose to send.
  ///
  /// Return after your app has stored or queued the result. The draft is then cleared. Throw an
  /// error if you can't accept it: the draft stays, and the user can try again.
  ///
  /// An audio file is temporary, so copy it before you return. The draft is locked while this
  /// method runs. The view and its delegate stay alive until it finishes, even if the user leaves
  /// the screen.
  ///
  /// - Parameters:
  ///   - view: The view that shows the draft.
  ///   - output: The text or the recording, in the format the user chose.
  /// - Throws: Any error that means the result wasn't accepted. The composer doesn't report it
  ///   back.
  func voiceComposerView(
    _ view: VoiceComposerView,
    submit output: VoiceComposerOutput
  ) async throws

  /// Tells you that the user changed ``VoiceComposerView/text``.
  ///
  /// It is also called when the text is cleared after you accept or discard a draft. It isn't
  /// called when you set the text yourself. The default implementation does nothing.
  ///
  /// - Parameter view: The view with the new text.
  func voiceComposerViewDidChangeText(_ view: VoiceComposerView)

  /// Tells you about a problem inside the composer.
  ///
  /// The panel already shows a message to the user. Errors that you throw from
  /// ``voiceComposerView(_:submit:)`` aren't reported here. The default implementation does
  /// nothing.
  ///
  /// - Parameters:
  ///   - view: The view that reports the error.
  ///   - error: The problem.
  func voiceComposerView(_ view: VoiceComposerView, didEncounter error: VoiceComposerError)
}

extension VoiceComposerViewDelegate {
  /// Does nothing.
  public func voiceComposerViewDidChangeText(_ view: VoiceComposerView) {}

  /// Does nothing.
  public func voiceComposerView(
    _ view: VoiceComposerView,
    didEncounter error: VoiceComposerError
  ) {}
}

/// A SwiftUI coordinator can change handlers while export is suspended.
@MainActor
protocol ComposerSubmissionSource: AnyObject {
  func submissionHandler() -> SubmissionHandler
}

extension VoiceComposerView: ComposerObserver {
  /// The text the user can edit.
  ///
  /// Reading it returns text that the user typed or edited, or that you set. A transcript or an
  /// enhanced text appears here only after the user edits it.
  ///
  /// Setting it replaces typed text. If a recording is open or a draft is being submitted, the new
  /// text waits until that draft is accepted or discarded. In ``SubmissionMode/audioOnly`` it waits
  /// until text is allowed. Nothing happens if another view is showing the same session.
  ///
  /// Setting it doesn't call the delegate.
  public var text: String {
    get { session.state.syncedText }
    set {
      if session.observer == nil {
        session.send(.configure(configuration))
      }

      if session.observer == nil || session.observer === self {
        session.send(.externalText(newValue))
      }
    }
  }

  func textDidChange(_ text: String) {
    delegate?.voiceComposerViewDidChangeText(self)
  }

  func report(_ error: VoiceComposerError) {
    delegate?.voiceComposerView(self, didEncounter: error)
  }

  func act(_ action: ComposerAction) {
    guard session.observer === self else {
      return
    }

    session.send(.action(action))
  }

  func confirm(_ format: MessageFormat) {
    guard let delegate else {
      render()
      return
    }

    if let source = delegate as? any ComposerSubmissionSource {
      act(.submit(format, handler: source.submissionHandler()))
    } else {
      act(
        .submit(format) { [self, delegate] output in
          try await delegate.voiceComposerView(self, submit: output)
        }
      )
    }
  }
}
