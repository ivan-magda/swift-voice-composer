# ``VoiceComposerProofreading``

Proofread plain text with Apple Intelligence or your own service.

## Overview

Add the `VoiceComposerProofreading` product to your app. It works with typed or dictated text without a panel, microphone or speech recognition session.

```swift
import VoiceComposerProofreading

let proofreader = Proofreader.onDevice
let corrected = try await proofreader.proofread(text, locale: locale)
```

Check ``Proofreader/availability(for:)`` to decide when to offer the action. The on-device engine requires iOS or macOS 26 or later, Apple Intelligence and a supported language. It fixes punctuation and capitalization and removes hesitations and repetitions. It never falls back to a server.

To choose a different engine, pass your own function. If it sends text to a server, tell people before they opt in.

```swift
let proofreader = Proofreader.custom { text, locale in
  try await api.proofread(text, locale: locale)
}
```

The custom engine works independently of Apple Intelligence. It rejects blank responses. To also check words and digits, pass `validation: .preserveWords`. This can reject spelling corrections. Neither setting guarantees the suggestion keeps the original meaning.

Cancel the task if the user edits the draft. Check that the suggestion still belongs to the same document and revision before you apply it.

## Topics

### Checking and correcting text

- ``Proofreader``
- ``ProofreadingError``
