import Foundation
import VoiceComposerProofreading

/// The panel needs the language of the current draft only. Playback and layout updates
/// can redraw the same transcript many times.
@MainActor
final class DraftProofreading {
  private struct Draft: Equatable, Sendable {
    let text: String
    let preferred: Locale

    @concurrent
    func identify() async -> ProofreadingLanguage? {
      guard !Task.isCancelled else {
        return nil
      }

      return ProofreadingLanguage.resolve(text, preferred: preferred)
    }
  }

  private var draft: Draft?
  private var language: ProofreadingLanguage?
  private var task: Task<Void, Never>?

  var isChecking: Bool {
    task != nil
  }

  func update(_ state: ComposerState?, render: @escaping @MainActor () -> Void) {
    // Keep the decision that authorized the request until it finishes.
    if state?.phase == .enhancing || state?.phase == .submitting {
      return
    }

    guard let state, state.canEnhance, state.configuration.proofreader?.usesDraftLanguage == true
    else {
      task?.cancel()
      task = nil
      draft = nil
      language = nil
      return
    }

    let next = Draft(text: state.draftText, preferred: state.configuration.locale)
    guard next != draft else {
      return
    }

    task?.cancel()
    draft = next
    language = nil
    task = Task { [weak self] in
      let result = await next.identify()
      guard !Task.isCancelled, let self else {
        return
      }

      task = nil
      language = result
      render()
    }
  }

  func configuration(for state: ComposerState) -> VoiceComposerConfiguration? {
    guard state.configuration.proofreader?.usesDraftLanguage == true else {
      return state.enhancementConfiguration
    }

    guard let language, let locale = language.locales.first else {
      return nil
    }

    var resolved = state.configuration
    resolved.locale = locale
    resolved.defaultProofreader = .onDevice(for: language)
    return resolved
  }
}
