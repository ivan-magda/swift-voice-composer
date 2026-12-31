<h1 align="center">VoiceComposer</h1>

<p align="center">
  <b>A message composer with voice input for Apple platforms.</b><br>
  Dictate a message and let on-device AI proofread it before you send it.
</p>

<p align="center">
  <a href="https://github.com/ivan-magda/swift-voice-composer/actions/workflows/ci.yml"><img src="https://github.com/ivan-magda/swift-voice-composer/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
  <a href="https://swiftpackageindex.com/ivan-magda/swift-voice-composer"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fivan-magda%2Fswift-voice-composer%2Fbadge%3Ftype%3Dswift-versions" alt="Swift versions"></a>
  <a href="https://swiftpackageindex.com/ivan-magda/swift-voice-composer"><img src="https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fivan-magda%2Fswift-voice-composer%2Fbadge%3Ftype%3Dplatforms" alt="Platforms"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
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

Talking is faster than typing, but long voice messages are boring to listen to. VoiceComposer turns what you say into text you can edit, and you can still send the recording. Speech recognition runs on the device too.

```swift
MessagesList()
  .voiceComposer(onSubmit: outbox.accept)
```

The modifier adds a panel at the bottom of your view. It handles recording, live transcription, playback and editing. Your app gets either a string or an audio file. UIKit and AppKit apps use the same panel as a native view.

Already have an editor? Add `VoiceComposerDictation` to [dictate into it](docs/Guide.md#dictation-without-the-panel) without linking the panel. For [proofreading alone](docs/Guide.md#proofreading-without-the-panel), add `VoiceComposerProofreading`. It needs no microphone or speech permissions.

```swift
import VoiceComposerProofreading

let corrected = try await Proofreader.onDevice.proofread(text, locale: locale)
```

## What people can do

- **Send text or audio.** Both are available after a pause. Your app decides which one is primary, or allows only one. [See the modes side by side](docs/Guide.md#choose-a-workflow).
- **Check before sending.** Listen to the recording, add to it, or tap a word to edit the text. Nothing is sent automatically.
- **Go back.** Undo the proofreading or return to the recording.
- **Type instead.** The panel also works as a regular text field.

## What runs on the device

| | iOS 26, macOS 26 and later | Older systems |
| --- | --- | --- |
| **Transcription** | SpeechAnalyzer | SFSpeechRecognizer, on-device only |
| **Proofreading** | Foundation Models, where [Apple Intelligence is available](https://support.apple.com/121115), or your own function | Your own function |

- **No server fallback.** If the device can't transcribe a language, the panel says so and keeps the recording. The system may download a speech model the first time.
- **The built-in Enhance only proofreads.** It fixes punctuation and capital letters and removes ums and repeats. If the model adds words, reorders them or changes a digit, the panel keeps your original text.
- **No networking code and no third-party dependencies.** Text goes to another service only if you plug one in.

### Optional TinyASR

[VoiceComposerTinyASR](https://github.com/ivan-magda/swift-voice-composer-tinyasr) adds offline English, Russian and Ukrainian recognition on iOS, iPadOS and native macOS. The optional package downloads its models on first use. The default Apple Speech integration has no dependency on it.

```swift
import VoiceComposer
import VoiceComposerTinyASR

var configuration = VoiceComposerConfiguration()
configuration.speechRecognition = .tinyASR()
```

The adapter detects one main language per take. To choose it yourself, use `.tinyASR(language: "ru")`. The [optional demo](Example/README.md#try-tinyasr) shows both the panel and a standalone editor.

## Get started

You need Xcode 26 or later. The [changelog](CHANGELOG.md) lists what changed in each version.

1. In Xcode, choose **File → Add Package Dependencies** and enter `https://github.com/ivan-magda/swift-voice-composer`. In a `Package.swift`, add:

   ```swift
   // In the package dependencies:
   .package(url: "https://github.com/ivan-magda/swift-voice-composer", from: "1.3.0")

   // In your target's dependencies:
   .product(name: "VoiceComposer", package: "swift-voice-composer")
   ```

2. Add `NSMicrophoneUsageDescription` and `NSSpeechRecognitionUsageDescription` to your app target. A sandboxed or hardened Mac app also needs **Audio Input**.
3. Apply the modifier to your message list or document and handle the result. `outbox` stands for your own code:

```swift
import VoiceComposer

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

If the closure throws, the draft stays in the panel. In UIKit and AppKit, add `VoiceComposerView` to your layout and set its delegate.

The [integration guide](docs/Guide.md) covers [drafts across navigation](docs/Guide.md#swiftui), [UIKit and AppKit](docs/Guide.md#uikit-and-appkit), [dictation languages](docs/Guide.md#speech-and-enhancement) and [apps that manage their own audio session](docs/Guide.md#audio-ownership).

For the full API, read the [documentation](https://ivan-magda.github.io/swift-voice-composer/documentation/).

### Try the sample

Open [VoiceComposerDemo.xcodeproj](Example/VoiceComposerDemo.xcodeproj) and run **VoiceComposerDemo** on an iPhone or iPad, or **VoiceComposerDemoMac** on a Mac. Debug builds start with a sample voice, so you don't need a microphone or a speech model. The [sample guide](Example/README.md) lists the launch arguments.

## On the Mac

The text, the player and the buttons sit in one card, built with AppKit. <kbd>⌘</kbd> <kbd>Return</kbd> sends the primary format, and <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>Return</kbd> sends the other one.

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/demos/mac-dark-poster.jpg">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/demos/mac-light-poster.jpg">
  <source media="(prefers-color-scheme: dark)" type="image/avif" srcset="docs/demos/mac-dark.avif">
  <source type="image/avif" srcset="docs/demos/mac-light.avif">
  <img src="docs/demos/mac-light-poster.jpg" width="100%" alt="The Mac panel: one card holds the live words, the recording and the buttons. Enhance proofreads the sentence and Command-Return sends it.">
</picture>

## Themes

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="docs/demos/themes-dark-poster.jpg">
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/demos/themes-light-poster.jpg">
  <source media="(prefers-color-scheme: dark)" type="image/avif" srcset="docs/demos/themes-dark.avif">
  <source type="image/avif" srcset="docs/demos/themes-light.avif">
  <img src="docs/demos/themes-light-poster.jpg" width="100%" alt="Four panels record the same words in the intelligence, aurora, sunset and accent themes">
</picture>

By default, the panel uses your app's accent color. You can pick a built-in theme or [bring your own colors](docs/Guide.md#themes):

```swift
var configuration = VoiceComposerConfiguration()
configuration.theme = .intelligence // also .aurora, .sunset and .accent
```

## Compatibility

iOS and iPadOS 16+, macOS 13+. It also compiles for Mac Catalyst, but running there isn't supported. See [tested systems](docs/Guide.md#tested-systems).

The interface is in [20 languages](docs/Guide.md#languages), with VoiceOver labels and Reduce Motion support. Dynamic Type works on iPhone and iPad.

## Help and development

Found a bug or have a question? [Open an issue](https://github.com/ivan-magda/swift-voice-composer/issues) and include the device and system version.

```sh
make format
make check
make test-mac
make test-ui
```

`make check` runs strict formatting checks, SwiftLint and simulator tests. Install SwiftLint first: `brew install swiftlint`. To pick a different simulator, use `make test DESTINATION='platform=iOS Simulator,name=iPhone Air'`. [Architecture](docs/Architecture.md) explains how the layers fit together.

## License

[MIT](LICENSE)
