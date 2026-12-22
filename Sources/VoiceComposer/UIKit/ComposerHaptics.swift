#if canImport(UIKit)
  import UIKit

  /// One light tap for each change of ownership. Recognition and layout stay silent.
  @MainActor
  final class ComposerHaptics {
    private let touch = UIImpactFeedbackGenerator(style: .light)
    private let settle = UIImpactFeedbackGenerator(style: .soft)
    private let result = UINotificationFeedbackGenerator()

    func update(_ state: ComposerState, from previous: ComposerState) {
      switch (previous.stage, state.stage) {
      case (.idle, .preparing), (.reviewing, .preparing):
        // Capture mutes the Taptic Engine. Respond before the microphone opens.
        touch.impactOccurred(intensity: 0.9)
      case (.recording, .finishing), (.recording, .reviewing):
        touch.impactOccurred(intensity: 0.7)
      default:
        break
      }

      if previous.editor.reveal != nil && state.editor.reveal == nil && state.canUndoEnhancement {
        settle.impactOccurred(intensity: 0.6)
      }

      if previous.submission != nil && state.submission == nil && state.notice == nil {
        result.notificationOccurred(.success)
      }

      if state.notice != nil && state.notice != previous.notice {
        result.notificationOccurred(.error)
      }
    }
  }
#endif
