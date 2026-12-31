# Changelog

## Unreleased

- The built-in Enhance button checks the current draft after dictation and edits. It appears when the on-device model supports every identified language. Custom proofreaders keep their own availability rules.
- When Enhance finds no changes, the panel briefly says so and keeps the player, cursor, selection and previous Undo in place.
- Try the optional TinyASR package in the demo with the panel or standalone editor. Choose automatic language detection or fix English, Russian or Ukrainian for the next take.
- Only ask people to review a failed transcription when the draft contains words.

- Choose an on-device speech engine with `configuration.speechRecognition` or `DictationModel.availability(for:using:)`. Apple Speech remains the default. Recognizers can report the language of a finished take through `DictationSession.detectedLocale`.

- Link `VoiceComposerDictation` to dictate into your own editor without the panel or proofreader. Existing apps can keep importing `VoiceComposer`.
- Proofread typed or dictated text with the standalone `VoiceComposerProofreading` product. Choose the on-device Apple model or your own service. The panel can use the same `Proofreader` through `configuration.defaultProofreader`.
- The built-in proofreader and custom services using `.preserveWords` accept “Café-12” and equivalent minus signs between digits. They reject joining “5-3” into “53”.
- Dictate into your own editor with `DictationSession`. Observe live revisions, stop for the final words or cancel without creating an audio file.
- Check on-device support with `DictationModel`. On version 26 and later your app can approve installation and show progress. The existing panel still sets up speech automatically.
- A recording that reaches its time limit after losing audio now reports the gap. Dictation keeps the words recognized from the remaining audio for review.

## 1.2.0 (2026-12-27)

- While the system downloads a speech model, the panel says so and shows the percent. A long first dictation no longer looks stuck.
- A long recording made while the system downloads a speech model gets its whole transcript. Before, only about the first 51 seconds could be transcribed.
- One status fades into the next instead of jumping.

## 1.1.0 (2026-12-25)

- 18 more interface languages: Arabic, Chinese (Simplified and Traditional), Dutch, French, German, Hindi, Indonesian, Italian, Japanese, Korean, Polish, Portuguese (Brazil), Spanish, Thai, Turkish, Ukrainian and Vietnamese.
- In a right-to-left app, the prompt of an empty transcript no longer goes under the send button.

## 1.0.0 (2026-12-24)

The first public version.

- One panel to record, pause, listen, add another take, edit and send text or audio. Your app accepts one result, and a rejected one stays in the panel for another attempt.
- One button always sends the words, another always sends the voice. Your app picks the primary format and whether the buttons show titles.
- On the Mac, one card holds the words, the player and the buttons. ⌘↩ and ⌥⌘↩ send from the keyboard, also on an iPad.
- Native UIKit and AppKit panels with SwiftUI modifiers for both. iOS and iPadOS 16 or later, macOS 13 or later.
- On-device transcription with SpeechAnalyzer, or with SFSpeechRecognizer on older systems. The app chooses the language.
- Optional text enhancement with Apple Foundation Models or your own function.
- Four color themes and custom ones.
- English and Russian controls, Dynamic Type, VoiceOver labels and Reduce Motion.
