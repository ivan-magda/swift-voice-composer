import Foundation

// MARK: - Text and selection

extension ComposerState {
  mutating func openEditor(at offset: Int) -> [ComposerEffect] {
    guard canEdit, let voice else {
      return []
    }

    let text = voice.transcript
    let cursor = max(0, min(offset, text.utf16.count))
    editor = EditorState(text: text, selection: NSRange(location: cursor, length: 0))
    stage = .editing
    notice = nil
    return stopPlayback()
  }

  mutating func edit(
    _ text: String,
    selection: NSRange,
    composing: Bool
  ) -> [ComposerEffect] {
    guard stage == .editing || stage == .idle, allowsText else {
      return []
    }

    editor.selection = selection
    editor.isComposing = composing
    if !composing && stage == .idle && text.isEmpty {
      applyDeferredText()
      return []
    }

    guard composing || text != editor.text else {
      return []
    }

    var effects: [ComposerEffect] = []
    if editor.request != nil || editor.reveal != nil {
      editor.request = nil
      editor.reveal = nil
      effects.append(.cancelEnhancement)
    }

    // Keep the committed string until the input method confirms its marked range.
    guard !composing else {
      return effects
    }

    if voice != nil {
      voice = nil
      effects.append(.discardAudio)
    }

    editor.beforeEnhancement = nil
    editor.text = text
    notice = nil
    stage = text.isEmpty ? .idle : .editing
    draftMode = text.isEmpty ? nil : mode
    if text.isEmpty {
      isSpoken = false
      detectedLocale = nil
    }

    if let externalText, text.isEmpty {
      self.externalText = nil
      setOrdinaryText(externalText)
    } else if externalText == nil {
      syncedText = text
      effects.append(.notifyText(text))
    }

    return effects
  }

  mutating func applyDeferredText() {
    guard let externalText, stage == .idle, !editor.isComposing, allowsText else {
      return
    }

    self.externalText = nil
    setOrdinaryText(externalText)
  }

  mutating func receiveExternalText(_ text: String) -> [ComposerEffect] {
    guard text != (externalText ?? syncedText) else {
      return []
    }

    let draftIsOpen = voice != nil || stage == .preparing || submission != nil
    if !allowsText || draftIsOpen || externalText != nil || editor.isComposing {
      externalText = text
      return []
    }

    setOrdinaryText(text)
    return [.cancelEnhancement]
  }

  mutating func setOrdinaryText(_ text: String) {
    syncedText = text
    editor = EditorState(text: text, selection: NSRange(location: text.utf16.count, length: 0))
    stage = text.isEmpty ? .idle : .editing
    draftMode = text.isEmpty ? nil : configuration.submissionMode
    isSpoken = false
    detectedLocale = nil
    notice = nil
  }
}

// MARK: - Suggestions

extension ComposerState {
  mutating func undoEnhancement() {
    guard canUndoEnhancement, let original = editor.beforeEnhancement else {
      return
    }

    editor = EditorState(text: original.text, selection: original.selection)
    notice = nil
  }

  mutating func enhance() -> [ComposerEffect] {
    guard canEnhance else {
      return []
    }

    let effects = openEditor(at: 0)
    let id = UUID()
    editor.request = id
    notice = nil
    return effects + [.enhance(id: id, text: editor.text)]
  }

  mutating func applyEnhancement(id: UUID, result: String?) -> [ComposerEffect] {
    guard editor.request == id else {
      return []
    }

    editor.request = nil
    guard let result, !result.isBlank else {
      return report(.enhancementFailed)
    }

    editor.reveal = Suggestion(id: id, text: result)
    return []
  }
}

// MARK: - Playback

extension ComposerState {
  mutating func togglePlayback() -> [ComposerEffect] {
    guard offersPlayback else {
      return []
    }

    if playback != .stopped {
      return stopPlayback()
    }

    // The new attempt answers for itself. Other messages still describe the draft.
    if notice == .failure(.playbackFailed) || notice == .failure(.audioAccessDenied) {
      notice = nil
    }

    let id = UUID()
    playback = .starting(id)
    if let voice, position >= voice.duration {
      position = 0
    }

    return [.play(id: id, position: position)]
  }

  mutating func seek(to time: TimeInterval) -> [ComposerEffect] {
    guard offersPlayback, let voice, time.isFinite else {
      return []
    }

    position = max(0, min(time, voice.duration))
    guard playback != .stopped else {
      return []
    }

    let effects = stopPlayback()
    return position < voice.duration ? effects + togglePlayback() : effects
  }

  mutating func stopPlayback() -> [ComposerEffect] {
    guard playback != .stopped else {
      return []
    }

    playback = .stopped
    return [.stopPlayback]
  }

  /// Only a finished take returns to its beginning. After a stop the next one continues it.
  mutating func endPlayback(with end: PlaybackEnd) -> [ComposerEffect] {
    playback = .stopped

    switch end {
    case .finished:
      position = 0
      return []
    case .interrupted:
      return []
    case .failed(let error):
      return report(error)
    }
  }
}
