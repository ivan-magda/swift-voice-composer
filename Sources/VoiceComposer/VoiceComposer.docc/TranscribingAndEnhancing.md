# Transcribing and enhancing text

How speech becomes text on the device, and how the Enhance button proofreads it.

## Choose the language

By default, the panel transcribes speech in ``VoiceComposerConfiguration/locale``, which defaults to the current locale. It doesn't detect the language: with an English locale, Russian speech comes out as nonsense. If that can happen in your app, let the user choose the language before recording.

Set ``VoiceComposerConfiguration/speechRecognition`` to use another on-device engine. It can report the detected language. A custom proofreader receives it if every take that added words reports the same locale. Otherwise the custom proofreader receives your configured locale.

## How Apple Speech transcribes audio

| System | Engine |
| --- | --- |
| iOS 26, macOS 26 and later | `SpeechAnalyzer`. The system may download a language model first. |
| Older systems | `SFSpeechRecognizer`, only on the device |

The package never sends audio to a server. If the device can't transcribe the language, the panel says so and keeps recording, except in ``SubmissionMode/textOnly``.

If transcription fails or takes too long, the recording stays available. If the draft has no words, the panel reports that transcription is unavailable. Otherwise, open the text and review it before sending.

## Use your own editor

The `VoiceComposerDictation` product provides `DictationModel` and `DictationSession` for apps with their own controls. See the VoiceComposerDictation reference for model installation and live transcription. If you use the panel too, `import VoiceComposer` gives you the same types.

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

On iOS 26, macOS 26 and later, the panel identifies languages from the draft after dictation and edits. It offers Enhance when the Apple Intelligence model is available for every language it identifies. Short or ambiguous drafts may have no button. Detection can miss a switch between languages that share a script.

The model proofreads the entire message together. It fixes punctuation and capital letters and removes repetitions. For a single language it can also remove hesitations. Custom proofreaders keep their own availability checks and receive the full text.

The panel compares the result with the original. If the model added or reordered words or changed a digit, the panel keeps the original text. This check isn't complete: a word that also appears elsewhere in the text can still be lost. The user can undo the change.

With any proofreader, an identical result briefly displays “No changes made”. The player stays in place for a paused recording. In the editor the selection and previous Undo stay intact.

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
