# Changelog

## 1.0.0-beta.1 (unreleased)

The first public version.

- One panel to record, pause, listen, add another take, edit and send text or audio. Your app accepts one result, and a rejected one stays in the panel for another attempt.
- One button always sends the words, another always sends the voice. Your app picks the primary format and whether the buttons show titles.
- On the Mac, one card holds the words, the player and the buttons. ⌘↩ and ⌥⌘↩ send from the keyboard, also on an iPad.
- Native UIKit and AppKit panels with SwiftUI modifiers for both. iOS and iPadOS 16 or later, macOS 13 or later.
- On-device transcription with SpeechAnalyzer, or with SFSpeechRecognizer on older systems. The app chooses the language.
- Optional text enhancement with Apple Foundation Models or your own function.
- Four color themes and custom ones.
- English and Russian controls, Dynamic Type, VoiceOver labels and Reduce Motion.

Known limits:

- On iOS 18 and macOS 15 only unit tests have run. iOS 16–17 and macOS 13–14 are built but haven't been run.
- Mac Catalyst builds, but run-time support is not claimed.
- Bluetooth headsets and a full VoiceOver pass still need a device check.
