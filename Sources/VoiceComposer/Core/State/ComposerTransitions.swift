import Foundation

extension ComposerState {
  mutating func transition(_ event: ComposerEvent) -> [ComposerEffect] {
    switch event {
    case .configure(let value):
      configuration = value
      if !allowsText {
        editor.isComposing = false
      }

      applyDeferredText()
      return []
    case .externalText(let text):
      return receiveExternalText(text)
    case .submitted(let attempt, let result):
      return finishSubmission(attempt, result)
    case .recognized(let attempt, let update):
      return recognize(attempt, update)
    case .transcriptVisible(let attempt):
      if voice?.attempt == attempt {
        voice?.awaitingPresentation = false
      }

      return []
    case .audioReady(let attempt, let duration, let complete, let error):
      return finishAudio(attempt, duration: duration, complete: complete, error: error)
    case .action(let action):
      guard submission == nil else {
        return []
      }

      return handleAction(action)
    }
  }
}

// MARK: - Actions

extension ComposerState {
  private mutating func handleAction(_ event: ComposerAction) -> [ComposerEffect] {
    switch event {
    case .discard:
      return reset()
    case .detach:
      return detach()
    case .capture(let input):
      return handleCapture(input)
    case .editor(let input):
      return handleEditor(input)
    case .player(let input):
      return handlePlayer(input)
    case .select(let format):
      if phase == .reviewing && selection != nil {
        selection = format
      }

      return []
    case .submit(let format, let handler):
      return submit(format, handler)
    }
  }

  private mutating func handleCapture(_ event: CaptureEvent) -> [ComposerEffect] {
    switch event {
    case .start:
      return start()
    case .cancelStart:
      return cancelStart()
    case .unavailable(let attempt):
      return pendingStart == attempt ? report(.recognitionUnavailable) : []
    case .startFailed(let attempt, let error):
      guard pendingStart == attempt else {
        return []
      }

      return cancelStart() + report(error)
    case .started(let attempt, let recognition):
      return startSegment(attempt, recognition)
    case .progress(let attempt, let duration, let level):
      if voice?.attempt == attempt && (stage == .recording || stage == .finishing) {
        voice?.duration = duration
        voice?.levels.append(level)
      }
    case .pause:
      return pause()
    case .stopped(let attempt):
      stopSegment(attempt)
    }

    return []
  }

  private mutating func handlePlayer(_ event: PlayerEvent) -> [ComposerEffect] {
    switch event {
    case .togglePlayback:
      return togglePlayback()
    case .seek(let time):
      return seek(time)
    case .playbackStarted(let id):
      if playback == .starting(id) {
        playback = .playing(id)
      }
    case .playbackProgress(let id, let time):
      if playback == .playing(id) {
        position = time
      }
    case .playbackEnded(let id, let error):
      if playback == .playing(id) || playback == .starting(id) {
        playback = .stopped
        position = 0
        return report(error)
      }
    }

    return []
  }

  private mutating func handleEditor(_ event: EditorEvent) -> [ComposerEffect] {
    switch event {
    case .openEditor(let offset):
      return openEditor(offset)
    case .edit(let text, let selection, let composing):
      return edit(text, selection: selection, composing: composing)
    case .returnToRecording:
      guard canReturn else {
        return []
      }

      editor = EditorState()
      stage = .reviewing
      notice = nil
      return [.cancelEnhancement]
    case .undoEnhancement:
      undoEnhancement()
    case .enhance:
      return enhance()
    case .enhanced(let id, let result):
      return applyEnhancement(id, result)
    case .cancelEnhancement:
      editor.request = nil
      editor.reveal = nil
      return [.cancelEnhancement]
    case .revealed(let id):
      if editor.reveal?.id == id {
        editor.finishReveal()
      }
    }

    return []
  }
}

// MARK: - Capture

extension ComposerState {
  private mutating func start() -> [ComposerEffect] {
    guard canStart || canResume else {
      return []
    }

    let id = UUID()
    if draftMode == nil {
      draftMode = configuration.submissionMode
      selection = mode.initialSelection
    }

    pendingStart = id
    stage = .preparing
    notice = nil
    return stopPlayback() + [.start(id)]
  }

  private mutating func cancelStart() -> [ComposerEffect] {
    guard stage == .preparing else {
      return []
    }

    if voice == nil {
      return reset()
    }

    pendingStart = nil
    stage = .reviewing
    return [.cancelStart]
  }

  private mutating func startSegment(
    _ attempt: UUID,
    _ recognition: RecognitionState
  ) -> [ComposerEffect] {
    guard pendingStart == attempt else {
      return []
    }

    var segment = voice ?? VoiceDraft()
    segment.prefix = segment.transcript
    segment.fragment = ""
    segment.recognition = recognition
    segment.awaitingPresentation = false
    segment.attempt = attempt
    segment.audioSettled = false
    segment.isReadable = false

    pendingStart = nil
    voice = segment
    stage = .recording
    position = 0

    if recognition == .incomplete || recognition == .disabled {
      voice?.missingWords = true
    }

    return []
  }

  private mutating func pause() -> [ComposerEffect] {
    if stage == .preparing {
      return cancelStart()
    }

    guard stage == .recording else {
      return []
    }

    stage = .finishing
    return [.pause]
  }

  private mutating func stopSegment(_ attempt: UUID) {
    guard voice?.attempt == attempt, stage == .recording || stage == .finishing else {
      return
    }

    stage = .reviewing
    if voice?.recognition.isPending == true {
      voice?.recognition = .finalizing
    }
  }

  private mutating func finishAudio(
    _ attempt: UUID,
    duration: TimeInterval,
    complete: Bool,
    error: VoiceComposerError?
  ) -> [ComposerEffect] {
    guard voice?.attempt == attempt, voice?.audioSettled == false,
      stage == .reviewing || stage == .editing
    else {
      return []
    }

    voice?.duration = duration
    voice?.isReadable = duration > 0
    voice?.audioSettled = true
    voice?.atLimit = error == .recordingLimitReached
    if !complete {
      voice?.isComplete = false
      if error == .recordingFailed || error == .insufficientStorage {
        // A capture/write failure can stop PCM delivery before speech receives the tail.
        voice?.missingWords = true
        if voice?.recognition == .ready {
          voice?.recognition = .incomplete
        }
      }
    }

    return report(error)
  }

  private mutating func recognize(
    _ attempt: UUID,
    _ update: RecognitionUpdate
  ) -> [ComposerEffect] {
    guard voice?.attempt == attempt, voice?.recognition.isPending == true else {
      return []
    }

    switch update {
    case .ready:
      if voice?.recognition == .preparing {
        voice?.recognition = .listening
      }
    case .partial(let text):
      voice?.fragment = text
    case .final(let text):
      return finishRecognition(text)
    case .failed(let text):
      if !text.isBlank {
        voice?.fragment = text
      }

      return markIncomplete(.recognitionFailed)
    case .timedOut:
      guard voice?.recognition == .finalizing else {
        return []
      }

      return markIncomplete(.recognitionTimedOut)
    }

    return []
  }

  private mutating func finishRecognition(_ text: String) -> [ComposerEffect] {
    guard voice?.recognition == .finalizing else {
      return []
    }

    if text.isBlank {
      // A nonempty prefix from earlier takes says nothing about this take.
      // Silence is not a failure, so the panel only says that it heard no words.
      return markIncomplete(nil)
    }

    voice?.fragment = text
    let complete = voice?.missingWords == false
    voice?.recognition = complete ? .ready : .incomplete
    voice?.awaitingPresentation = complete
    return []
  }

  private mutating func markIncomplete(_ error: VoiceComposerError?) -> [ComposerEffect] {
    voice?.recognition = .incomplete
    voice?.missingWords = true
    return report(error)
  }
}

// MARK: - Submission and lifetime

extension ComposerState {
  private mutating func submit(
    _ format: MessageFormat,
    _ handler: @escaping SubmissionHandler
  ) -> [ComposerEffect] {
    guard canSubmit(format) else {
      return []
    }

    let id = UUID()
    let text = stage == .editing ? editor.text : voice?.transcript
    submission = id
    notice = nil
    return stopPlayback() + [.submit(id, format == .text ? text : nil, handler)]
  }

  private mutating func finishSubmission(
    _ attempt: UUID,
    _ result: SubmissionResult
  ) -> [ComposerEffect] {
    guard submission == attempt else {
      return []
    }

    submission = nil
    switch result {
    case .accepted:
      return reset()
    case .rejected:
      notice = .rejected
      return []
    case .exportFailed:
      return report(.exportFailed)
    }
  }

  private mutating func reset() -> [ComposerEffect] {
    let next = externalText
    let notify = !syncedText.isEmpty && next == nil
    self = ComposerState(configuration: configuration)
    externalText = next
    applyDeferredText()

    var effects: [ComposerEffect] = [.cancelEnhancement, .discardAudio]
    if notify {
      effects.append(.notifyText(""))
    }

    return effects
  }

  private mutating func detach() -> [ComposerEffect] {
    editor.request = nil
    editor.finishReveal()
    editor.isComposing = false
    applyDeferredText()
    let effects = stopPlayback() + pause()
    return effects + [.cancelEnhancement]
  }

  mutating func report(_ error: VoiceComposerError?) -> [ComposerEffect] {
    guard let error else {
      return []
    }

    notice = .failure(error)
    return [.report(error)]
  }
}
