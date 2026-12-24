<h1 align="center">VoiceComposer</h1>

<p align="center">
  <b>A message composer with voice input for Apple platforms.</b><br>
  Dictate a message and let on-device AI proofread it before you send it.
</p>

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/demos/hero-dark-poster.jpg">
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/demos/hero-light-poster.jpg">
    <source media="(prefers-color-scheme: dark)" type="image/avif" srcset="docs/demos/hero-dark.avif">
    <source type="image/avif" srcset="docs/demos/hero-light.avif">
    <img
      src="docs/demos/hero-light-poster.jpg"
      alt="Someone dictates an order for 4,000 lattes. Words appear in a glowing card, the recording scatters into particles, Enhance removes the stumble and the text goes out as a message."
      width="100%"
    />
  </picture>
</p>

<p align="center"><sub>The order comes from the first public iPhone call, January 9, 2007. Recorded from the real panel in the iOS simulator, with scripted speech and enhancement.</sub></p>

Talking is faster than typing, but long voice messages are boring to listen to. VoiceComposer turns what you say into text you can edit, and you can still send the recording. Speech recognition runs on the device too.

```swift
MessagesList()
  .voiceComposer(onSubmit: outbox.accept)
```

One modifier adds recording, live transcription, playback, editing and the transitions between them. Your app receives one result: a string or an audio file.

<p align="center">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/iOS%20%7C%20iPadOS-16%2B-blue" alt="iOS and iPadOS 16 or later">
  <img src="https://img.shields.io/badge/macOS-13%2B-blue" alt="macOS 13 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
</p>

## Speech stays on the device

| | iOS 26, macOS 26 and later | Older systems |
| --- | --- | --- |
| **Transcription** | SpeechAnalyzer | SFSpeechRecognizer, on-device mode required |
| **Proofreading** (the Enhance button) | Foundation Models, where Apple Intelligence is available | Your own function |

- **No server fallback.** If the device can't transcribe a language, the recording stays available and the panel says so. The system may download a speech model the first time.
- **Enhance only proofreads.** It fixes punctuation and capital letters and removes ums and repeats. If the model adds words, reorders them or changes a digit, the panel keeps your original text.
- **No networking code and no third-party dependencies.** Audio leaves the panel when someone sends it. Text goes to another service only if you plug one in.

## What people can do

- **Send text or audio.** After a pause there are two buttons, one for the text and one for the recording. You choose which one is the main one, or keep only one of them. [See the modes side by side](docs/Guide.md#choose-a-workflow).
- **Check before sending.** Listen to the recording, add to it, or tap a word to edit the text. Nothing is sent until you press a send button.
- **Go back.** Restore the recording after an enhancement. If your app rejects a result, the draft stays in the panel.
- **Type.** The same field works without a microphone.

## On the Mac

The words, the player and the buttons share one card, built with AppKit. <kbd>⌘</kbd> <kbd>Return</kbd> sends the primary format, <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Return</kbd> the other one.

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/demos/mac-dark-poster.jpg">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/demos/mac-light-poster.jpg">
  <source media="(prefers-color-scheme: dark)" type="image/avif" srcset="docs/demos/mac-dark.avif">
  <source type="image/avif" srcset="docs/demos/mac-light.avif">
  <img src="docs/demos/mac-light-poster.jpg" width="100%" alt="The Mac panel: one card holds the live words, the recording and the buttons. Enhance cleans up the sentence and Command-Return sends it.">
</picture>

## Themes

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/demos/themes-dark-poster.jpg">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/demos/themes-light-poster.jpg">
  <source media="(prefers-color-scheme: dark)" type="image/avif" srcset="docs/demos/themes-dark.avif">
  <source type="image/avif" srcset="docs/demos/themes-light.avif">
  <img src="docs/demos/themes-light-poster.jpg" width="100%" alt="Four panels record the same words in the intelligence, aurora, sunset and accent themes">
</picture>

The panel follows your app's accent color. Pick a built-in theme or [bring your own colors](docs/Guide.md#themes):

```swift
var configuration = VoiceComposerConfiguration()
configuration.theme = .intelligence // also .aurora, .sunset and .accent
```

## Get started

**Pre-release.** The API can change before 1.0. You need Xcode with Swift 6.2 and the version 26 SDKs, or newer.

1. In Xcode, choose **File → Add Package Dependencies** and enter `https://github.com/ivan-magda/swift-voice-composer`. Select the `main` branch.
2. Add `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` to your app target. A sandboxed Mac app also needs **Audio Input**.
3. Apply the modifier to your message list or document and accept the result:

```swift
MessagesList()
  .voiceComposer { output in
    switch output {
    case .text(let text):
      try await outbox.enqueue(text)
    case .audio(let recording):
      // Copy the temporary file before returning.
      try await outbox.copyAndEnqueue(recording.fileURL, duration: recording.duration)
    }
  }
```

Throw to keep the draft in the panel. In UIKit and AppKit, add `VoiceComposerView` to your layout and set its delegate.

The [integration guide](docs/Guide.md) covers [drafts across navigation](docs/Guide.md#swiftui), [UIKit and AppKit](docs/Guide.md#uikit-and-appkit), [dictation languages](docs/Guide.md#speech-and-enhancement) and [apps that manage their own audio session](docs/Guide.md#audio-ownership).

### Try the sample

Open [VoiceComposerDemo.xcodeproj](Example/VoiceComposerDemo.xcodeproj) and run **VoiceComposerDemo** on an iPhone or iPad, or **VoiceComposerDemoMac** on a Mac. Debug builds start with a sample voice, so you need neither a microphone nor a speech model. The [sample guide](Example/README.md) lists the launch arguments.

## Compatibility

iOS and iPadOS 16+, native macOS 13+. Mac Catalyst builds, but we don't claim run-time support. Most hands-on testing happened on iOS 26–27 and macOS 27. [Tested systems](docs/Guide.md#tested-systems) lists what we ran and what still needs a device.

The controls speak English and Russian and support Dynamic Type, VoiceOver labels and Reduce Motion.

## Development

```sh
make format
make check
make test-mac
make test-ui
```

`make check` runs strict formatting checks, SwiftLint and simulator tests. To pick a different simulator, use `make test DESTINATION='platform=iOS Simulator,name=iPhone Air'`. [Architecture](docs/Architecture.md) explains how the layers fit together.

## License

[MIT](LICENSE)
