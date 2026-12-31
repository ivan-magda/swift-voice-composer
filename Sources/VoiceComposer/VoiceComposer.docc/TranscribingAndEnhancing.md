# Transcribing and enhancing text

How speech becomes text on the device, and how the Enhance button proofreads it.

## Choose the language

The panel transcribes speech in ``VoiceComposerConfiguration/locale``, which defaults to the current locale. It doesn't detect the language: with an English locale, Russian speech comes out as nonsense. If that can happen in your app, let the user choose the language before recording.

## How speech is transcribed

| System | Engine |
| --- | --- |
| iOS 26, macOS 26 and later | `SpeechAnalyzer`. The system may download a language model first. |
| Older systems | `SFSpeechRecognizer`, only on the device |

The package never sends audio to a server. If the device can't transcribe the language, the panel says so and keeps recording, except in ``SubmissionMode/textOnly``.

If transcription fails or takes too long, the words recognized so far stay. The user has to open the text and check it before sending it. The recording isn't affected.

## Use your own editor

Check ``DictationModel/availability(for:)`` when the user selects a language. Keep the returned model for your mic button. On older systems, `systemManaged` means the recognizer can operate locally but the system doesn't expose installation status.

If the model needs installation, show the resolved locale and ask the user before calling ``DictationModel/Installation/install(onProgress:)``. The system may retry a submitted request later. Checking the model and starting a ``DictationSession`` never request a download.

Call ``DictationSession/start(using:)`` on a tap. Each update replaces the entire dictated part of your draft. Call ``DictationSession/stop()`` to receive the final words or ``DictationSession/cancel()`` to ignore pending results. Cancel any app-owned model lookup separately when switching documents.

## Proofread text in your own editor

Add the `VoiceComposerProofreading` product to your target. It needs no microphone or speech permissions. Check support for the language of the text before offering the action.

```swift
import VoiceComposerProofreading

let proofreader = Proofreader.onDevice
if proofreader.isAvailable(for: locale) {
  let corrected = try await proofreader.proofread(text, locale: locale)
  // Offer the suggestion if the document and text haven't changed.
}
```

Cancel the task when the user edits the text. An unchanged result is a success. On failure, keep the original. The on-device engine never sends text to a server.

## Proofread with the Apple model

By default, the panel offers an Enhance button on iOS 26, macOS 26 and later, where the Apple Intelligence model is available and supports the language. It fixes punctuation and capital letters, and removes hesitations and repetitions.

The panel compares the result with the original. If the model added or reordered words or changed a digit, the panel keeps the original text. This check isn't complete: a word that also appears elsewhere in the text can still be lost. The user can undo the change.

## Share a custom proofreader with the panel

With ``TextEnhancement/automatic``, the panel uses ``VoiceComposerConfiguration/defaultProofreader``. It starts with the Apple engine. To share your own proofreader, link both products.

```swift
import VoiceComposer
import VoiceComposerProofreading

let proofreader = Proofreader.custom { text, locale in
  try await api.proofread(text, locale: locale)
}

configuration.defaultProofreader = proofreader
```

Custom proofreaders reject blank responses. Pass `validation: .preserveWords` to also check the words and digits as the Apple engine does. This can reject spelling changes.

To override the panel's default with a function, use ``TextEnhancement/custom(_:)``.

```swift
configuration.textEnhancement = .custom { text, locale in
  try await editor.proofread(text, locale: locale)
}
```

The function gets only the text and the locale, and runs off the main actor. The panel shows its result as is. If it throws or returns blank text, the original stays.

If your function sends text to a server, tell your users.

To hide the button, set ``TextEnhancement/disabled``.
