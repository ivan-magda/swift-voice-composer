import Foundation

extension ComposerState {
  var showsRecorder: Bool {
    stage != .idle && stage != .editing
  }

  var showsPlayer: Bool {
    stage == .finishing || stage == .reviewing
  }

  var showsPicker: Bool {
    showsPlayer && selection != nil
  }

  var usesDirectActions: Bool {
    mode == .textAndAudio(.directActions)
  }

  var primaryFormat: MessageFormat {
    if stage == .editing || mode == .textOnly {
      return .text
    }

    return selection ?? .audio
  }

  var isPlaying: Bool {
    if case .playing = playback {
      return true
    }

    return false
  }

  func actionTitle(_ format: MessageFormat) -> String {
    switch (configuration.submitAction, format) {
    case (.send, .text): ComposerLabel.sendText.title
    case (.send, .audio): ComposerLabel.sendAudio.title
    case (.save, .text): ComposerLabel.saveText.title
    case (.save, .audio): ComposerLabel.saveAudio.title
    }
  }

  var status: ComposerLabel? {
    if submission != nil {
      return configuration.submitAction == .save ? .saving : .sending
    }

    switch notice {
    case .failure(let error): return error.label
    case .rejected: return .rejected
    case nil: break
    }

    switch stage {
    case .preparing:
      return .preparing
    case .finishing:
      return .preparingAudio
    case .recording:
      return voice?.recognition == .preparing ? .loading : nil
    case .reviewing:
      return reviewStatus
    case .editing:
      if !allowsText {
        return .restricted
      }

      return canReturn ? .warning : nil
    default:
      return nil
    }
  }

  private var reviewStatus: ComposerLabel? {
    if (primaryFormat == .audio && !allowsAudio) || (primaryFormat == .text && !allowsText) {
      return .restricted
    }

    guard let voice else {
      return nil
    }

    if voice.recognition.isPending || voice.awaitingPresentation {
      return .finishing
    }

    if voice.recognition == .incomplete && allowsText {
      return voice.transcript.isEmpty ? .noSpeech : .incomplete
    }

    if !voice.audioSettled {
      return .preparingAudio
    }

    return voice.isComplete && voice.isReadable ? nil : .incompleteAudio
  }
}

/// Scale each visible column to the loudest sample it represents.
struct Waveform {
  static func peaks(_ samples: [Float], columns: Int) -> [CGFloat] {
    guard columns > 0, !samples.isEmpty else {
      return []
    }

    return (0..<columns).map { column in
      let start = column * samples.count / columns
      let end = max(start + 1, (column + 1) * samples.count / columns)
      return CGFloat(samples[start..<end].max() ?? 0)
    }
  }

  static func time(_ seconds: TimeInterval) -> String {
    let total = Int(max(0, seconds))
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}
