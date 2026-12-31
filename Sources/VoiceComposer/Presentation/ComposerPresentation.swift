import Foundation

extension ComposerState {
  /// The first take has nothing to show yet. The idle field stays until audio really arrives.
  var isOpening: Bool {
    stage == .preparing && voice == nil
  }

  var showsRecorder: Bool {
    stage != .idle && stage != .editing && !isOpening
  }

  /// The timeline survives the short preparation of another take.
  var showsTrack: Bool {
    showsRecorder && (stage != .preparing || voice != nil)
  }

  /// Without text there is only a field to start from. The timeline then takes its place.
  var showsCard: Bool {
    mode != .audioOnly || !showsRecorder
  }

  var showsPlayer: Bool {
    stage == .finishing || stage == .reviewing
  }

  /// The finished take stays readable while the next one prepares, together with its symbol.
  var showsPlaySymbol: Bool {
    showsPlayer || (stage == .preparing && voice != nil)
  }

  /// What the main button offers. A short preparation keeps the previous offer.
  var captureOffer: ComposerLabel {
    switch stage {
    case .preparing where isDelayed:
      return .cancel
    case .preparing where voice != nil:
      return .resume
    case .recording:
      return .pause
    case .finishing, .reviewing:
      return .resume
    default:
      return .start
    }
  }

  /// While a take prepares, the button takes it back.
  var canCapture: Bool {
    canStart || canResume || stage == .preparing || stage == .recording
  }

  /// Every seek starts the player again. The pause symbol must not blink meanwhile.
  var isPlaying: Bool {
    playback != .stopped
  }

  /// Most updates, such as a new word, leave every control in place and need no departing copies.
  func canRemoveControls(shownIn previous: ComposerState) -> Bool {
    previous.phase != phase
      || previous.status != status
      || previous.canEdit != canEdit
      || previous.canReturn != canReturn
      || previous.canUndoEnhancement != canUndoEnhancement
  }

  var inputLabel: ComposerLabel {
    configuration.submitAction == .save ? .notePlaceholder : .placeholder
  }

  /// What the empty field says.
  var prompt: ComposerLabel {
    if isOpening {
      return .preparing
    }

    if mode == .audioOnly {
      return .voicePlaceholder
    }

    return stage == .recording ? .listening : inputLabel
  }

  var status: ComposerLabel? {
    if submission != nil {
      return configuration.submitAction == .save ? .saving : .sending
    }

    switch notice {
    case .failure(let error):
      if error == .recognitionFailed || error == .recognitionTimedOut {
        // The review prompt only makes sense if this draft has words to review.
        if voice?.transcript.isBlank != false {
          return .recognitionUnavailable
        }
      }

      return error.label
    case .rejected: return .rejected
    case nil: break
    }

    if editor.unchangedRequest != nil {
      return .noChanges
    }

    switch stage {
    case .preparing:
      // The field itself says so before the first take.
      return isDelayed && !isOpening ? .preparing : nil
    case .finishing:
      return voice?.recognition.isPending == true ? recognitionStatus : .preparingAudio
    case .recording:
      guard isDelayed, voice?.recognition == .preparing else {
        return nil
      }

      return isDownloadingModel ? .downloading : .loading
    case .reviewing:
      return reviewStatus
    case .editing:
      if !allowsText {
        return .restricted
      }

      return explainsEditing && canReturn && phase != .enhancing ? .warning : nil
    default:
      return nil
    }
  }

  /// A new status moves on screen and is announced. A new percent does neither, so only
  /// the text carries it.
  var statusText: String? {
    guard status == .downloading, let percent = voice?.modelDownload, percent > 0 else {
      return status?.title
    }

    return String(
      format: ComposerLabel.downloadingProgress.title,
      percent.formatted(.percent)
    )
  }

  /// After a pause nothing else moves, and a long download would look stuck.
  var animatesStatus: Bool {
    status == .downloading && showsPlayer
  }

  private var isDownloadingModel: Bool {
    voice?.modelDownload.map { $0 < 100 } == true
  }

  private var recognitionStatus: ComposerLabel {
    isDownloadingModel ? .downloading : .finishing
  }

  private var reviewStatus: ComposerLabel? {
    if (primaryFormat == .audio && !allowsAudio) || (primaryFormat == .text && !allowsText) {
      return .restricted
    }

    guard let voice else {
      return nil
    }

    if voice.recognition.isPending || voice.awaitingPresentation {
      return recognitionStatus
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

/// One visual scale for the live strip and the player.
struct Waveform {
  /// Decibels flatten speech into a wall of equal bars. The curve restores its rhythm.
  static func height(for level: CGFloat) -> CGFloat {
    2.5 + 25.5 * pow(min(1, max(0, level)), 2.1)
  }

  static func peaks(of samples: [Float], columns: Int) -> [CGFloat] {
    guard columns > 0, !samples.isEmpty else {
      return []
    }

    guard samples.count > columns else {
      return stretched(samples, columns: columns)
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

  /// Tenths keep the counter alive between words.
  static func elapsed(_ seconds: TimeInterval) -> String {
    let separator = Locale.current.decimalSeparator ?? "."
    return time(seconds) + separator + String(Int(max(0, seconds) * 10) % 10)
  }
}

// MARK: - Interpolation

extension Waveform {
  /// A short phrase has fewer samples than columns. Interpolate instead of drawing steps.
  private static func stretched(_ samples: [Float], columns: Int) -> [CGFloat] {
    (0..<columns).map { column in
      let place = Double(column) * Double(samples.count - 1) / Double(max(1, columns - 1))
      let left = Int(place)
      let right = min(samples.count - 1, left + 1)
      let blend = Float(place - Double(left))
      return CGFloat(samples[left] + (samples[right] - samples[left]) * blend)
    }
  }
}
