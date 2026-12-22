#if canImport(UIKit)
  import Foundation

  /// Receives the result explicitly confirmed by the user.
  @MainActor
  public protocol VoiceComposerViewDelegate: AnyObject {
    /// Copy temporary audio before returning. Throw to keep the draft for another attempt.
    func voiceComposerView(
      _ view: VoiceComposerView,
      submit output: VoiceComposerOutput
    ) async throws

    /// Called for ordinary text changes, including clearing an accepted text draft.
    func voiceComposerViewDidChangeText(_ view: VoiceComposerView)

    /// Reports composer failures only. Errors thrown by the receiver stay in the app.
    func voiceComposerView(_ view: VoiceComposerView, didEncounter error: VoiceComposerError)
  }

  extension VoiceComposerViewDelegate {
    public func voiceComposerViewDidChangeText(_ view: VoiceComposerView) {}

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
    /// The ordinary editable draft. Partial recognition and model suggestions remain private.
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
        act(.submit(format, source.submissionHandler()))
      } else {
        act(
          .submit(format) { [self, delegate] output in
            try await delegate.voiceComposerView(self, submit: output)
          }
        )
      }
    }
  }
#endif
