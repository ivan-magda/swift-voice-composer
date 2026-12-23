/// What the button that confirms one format says and does. Each platform decides where
/// it stands, whether it stays visible while a take is recorded and if the title fits.
struct SubmitControl: Equatable {
  let format: MessageFormat
  let isPrimary: Bool
  let isEnabled: Bool
  let symbol: String

  /// The complete action for VoiceOver and tooltips.
  let label: String

  /// The short name of the format.
  let title: String
}

extension ComposerState {
  /// The format the main button confirms. When the app no longer takes the preferred one,
  /// the other becomes the main one.
  var primaryFormat: MessageFormat {
    guard stage != .editing else {
      return .text
    }

    switch mode {
    case .textOnly:
      return .text
    case .audioOnly:
      return .audio
    case .textAndAudio(let primary):
      guard allowsText, allowsAudio else {
        return allowsAudio ? .audio : .text
      }

      return primary
    }
  }

  /// `nil` when the current draft has no such result.
  func submitControl(for format: MessageFormat) -> SubmitControl? {
    guard offers(format) else {
      return nil
    }

    return SubmitControl(
      format: format,
      isPrimary: format == primaryFormat,
      isEnabled: canSubmit(format),
      symbol: configuration.submitAction == .save ? "checkmark" : "arrow.up",
      label: actionLabel(for: format).title,
      title: format == .text ? ComposerLabel.text.title : ComposerLabel.audio.title
    )
  }
}

// MARK: - Labels

extension ComposerState {
  private func offers(_ format: MessageFormat) -> Bool {
    switch format {
    case .text:
      mode != .audioOnly
    case .audio:
      // An edited transcript no longer matches the recording.
      mode != .textOnly && stage != .editing
    }
  }

  private func actionLabel(for format: MessageFormat) -> ComposerLabel {
    switch (configuration.submitAction, format) {
    case (.send, .text): .sendText
    case (.send, .audio): .sendAudio
    case (.save, .text): .saveText
    case (.save, .audio): .saveAudio
    }
  }
}
