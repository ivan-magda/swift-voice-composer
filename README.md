# VoiceComposer

Speak once, then choose text or audio. VoiceComposer adds a native input panel to a chat, notes app or document. It handles recording, live transcription, playback, editing and the transitions between them. Your app accepts one result.

```swift
MessagesList()
  .voiceComposer(onSubmit: outbox.accept)
```

![Dictation, enhancement and the return to the recording on an iPhone](docs/demos/voice-composer.webp)

On the Mac the words, the player and the buttons share one card:

![The Mac panel while recording and while playing the paused draft](docs/demos/mac-panel.png)

[Watch the video](docs/demos/voice-composer.mp4) · [Run the sample app](Example/README.md)

**Pre-release.** The package targets iOS and iPadOS 16+ and native macOS 13+. The Mac Catalyst build is experimental. See [Tested systems](#tested-systems) for what has been run and what still needs a device. The video was recorded in the iOS simulator with the sample's synthesized speech and scripted enhancement.

## Try it locally

Open [VoiceComposerDemo.xcodeproj](Example/VoiceComposerDemo.xcodeproj). Choose **VoiceComposerDemo** for iPhone or iPad, or **VoiceComposerDemoMac** for Mac. In Debug, the **Sample** input needs neither microphone access nor a downloaded model. Switch to **Use microphone** for live input.

1. Tap the microphone once. The live text grows above the waveform. Tap **Pause** when you're done.
2. Play, scrub or add another take. Audio can be ready before the last words arrive. On iPhone and iPad, the arrow in the card sends the words and the one in the player sends the recording. On the Mac, the second button has a title. The filled one is the primary format, text by default.
3. Tap a word to edit, or request an enhancement. **Restore recording** brings back the original words and audio until your first committed edit. After that, only text remains, even if you undo the edit. The panel explains this once per person and remembers it in `UserDefaults.standard`. **Undo enhancement** restores the text before the most recent suggestion without bringing back discarded audio.
4. Confirm the result. A failed handoff keeps the draft available for a new attempt.

On a Mac, or an iPad with a keyboard, ⌘↩ sends the primary format and ⌥⌘↩ the other one. Space plays the recording. Escape stops recording and keeps the draft. These keys work while the panel has the focus, so they never take over your app's own shortcuts.

Typing works without a microphone. Return inserts a newline. Nothing is submitted by releasing a button, pausing, timing out or finishing an animation.

## Add the package

Use Xcode with Swift 6.2 or newer and the version 26 SDKs or newer. In **File → Add Package Dependencies**, add the local checkout and link **VoiceComposer** to your app. The package has no third-party dependencies.

Add usage descriptions to your app target. Use wording that describes what your app does with the input.

| Key | When needed |
| --- | --- |
| `NSMicrophoneUsageDescription` | Recording and dictation |
| `NSSpeechRecognitionUsageDescription` | The `SFSpeechRecognizer` path, including on-device transcription on older systems |

For a sandboxed or hardened Mac app, including Catalyst, enable **Audio Input**. See the [sample entitlements](Example/AudioInput.entitlements). The package includes English and Russian controls. An app shipping other localizations can enable `CFBundleAllowMixedLocalizations` to let the system select an available package language.

## SwiftUI

Apply the modifier to the document area. It reserves space for the input bar and puts the transcript above it. Empty space remains interactive.

```swift
import SwiftUI
import VoiceComposer

struct NotesScreen: View {
  @StateObject private var session = VoiceComposerSession()
  @State private var draft = ""

  let save: @MainActor (VoiceComposerOutput) async throws -> Void

  private var settings: VoiceComposerConfiguration {
    var options = VoiceComposerConfiguration()
    options.submitAction = .save
    options.submissionMode = .textAndAudio(primary: .text)
    return options
  }

  var body: some View {
    ScrollView {
      Text("Trip notes")
    }
    .voiceComposer(
      text: $draft,
      configuration: settings,
      session: session,
      onSubmit: save
    )
  }
}
```

Omit `session` for a panel-owned draft. To keep a draft across navigation or a change of layout, store one session per document and window above the changing view. Keep the document's binding and submission closure with that session. Observe `phase` and `hasDraft`, call `pause()` before navigating, or `discard()` to clear the draft. For a document that is not on screen, also clear its binding. Detaching a panel stops the microphone, and so does minimizing its window or sending it to the background. Reopening it requires a new tap to resume.

The binding tracks ordinary editable text. Interim words and unedited suggestions stay inside the panel. If the app writes new text during recording or submission, the latest value waits until the current draft is accepted or discarded. The optional `leading` and `trailing` builders place your controls next to the field. [SwiftUI example](Example/App/DemoWindow.swift)

## UIKit and AppKit

Add the self-sizing view to a vertical stack at the bottom of the document. Pass an ancestor that spans the space above the bar, so the floating transcript can receive taps and clicks. In UIKit, place the stack above the keyboard layout guide. [Complete native integration](Example/App/Hosts/NativeDocument.swift)

```swift
let composer = VoiceComposerView(overlayContainer: view)
composer.delegate = self
composer.leadingView = attachButton
bottomStack.addArrangedSubview(composer)
```

On the Mac, `leadingView` and `trailingView` stand inside the card. Use controls without a background, up to 28 points tall. On iOS they stand beside the field.

The delegate is weak. Implement `voiceComposerView(_:submit:)` to accept the result. The optional `voiceComposerViewDidChangeText(_:)` and `voiceComposerView(_:didEncounter:)` report editable text changes and component errors. Read and set `composer.text` for the ordinary draft. You can also pass `configuration:` and `session:` to the initializer.

## Accept a result

The async handler runs on the main actor. Return successfully once your app has stored the content or queued it locally. Throw before acceptance to keep the draft. Do not throw after your app has already accepted it. Your app owns retries of any subsequent network delivery.

```swift
@MainActor
func accept(_ output: VoiceComposerOutput) async throws {
  switch output {
  case .text(let text):
    try await outbox.enqueue(text)
  case .audio(let recording):
    try await outbox.copyAndEnqueue(recording.fileURL, duration: recording.duration)
  }
}
```

**Copy the temporary M4A before returning.** The library keeps the file readable until the handler exits, including when the user switches documents. Perform the copy off the main actor and roll back partial writes on failure. The sample uses [an asynchronous copy](Example/App/Documents/DemoRecording.swift) and an [in-memory outbox](Example/App/Documents/DemoDocument.swift). Only the selected representation reaches the handler. Choosing text never exports audio.

SwiftUI's optional `onError` and the native delegate report `VoiceComposerError` separately. The app's own thrown error isn't sent back to it. Include `@unknown default` when switching over composer errors.

## Choose a workflow

Set `VoiceComposerConfiguration.submissionMode` before starting the draft.

| Mode | After pausing |
| --- | --- |
| `.textAndAudio(primary: .text)` | Both results can be sent. The primary one gets the filled button. Pass `.audio` for voice-first apps. |
| `.textOnly` | Dictate or type. Audio stays local to review. |
| `.audioOnly` | Record and play without an editor, speech permission or enhancement. |

Use `submitAction = .save` for notes. The default is `.send`. Set `submitButtonStyle = .titleAndIcon` to add short titles where they fit. On the Mac, the secondary button always has one. A draft keeps the formats it started with. Changing the configuration can't silently add an output to that draft.

### Theme

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/demos/themes-dark.png">
  <img alt="The intelligence, aurora, sunset and accent themes while recording" src="docs/demos/themes-light.png">
</picture>

The panel follows your app's accent color by default. Pick a built-in theme or describe your own:

```swift
configuration.theme = .intelligence // also .aurora, .sunset and .accent
configuration.theme = VoiceComposerTheme(
  tint: .teal,
  glow: [.mint, .cyan, .indigo]
)
```

`tint` colors the primary action, the played part of the waveform and the caret. White symbols sit on it, so keep the contrast at 4.5:1 or higher. `glow` lists up to eight colors that flow around the card and through new words and the live waveform. Leave it empty to derive the light from the main color. Recording stays red in every theme. You can change the theme while a draft is open.

### Speech and enhancement

The panel doesn't detect the spoken language. It uses `configuration.locale`, which defaults to `Locale.current`. Many people speak a language other than their device's: with a US English locale, Russian speech goes to the English recognizer and comes out as nonsense. If that can happen in your app, let people choose the language and set the locale before recording:

```swift
configuration.locale = Locale(identifier: "ru-RU")
```

On version 26 and later the package checks Apple SpeechAnalyzer modules and language assets. The system may need to download a model. Older systems use SFSpeechRecognizer with on-device recognition required. The library doesn't fall back to server recognition. Missing or failed transcription leaves audio available when allowed. Review incomplete text manually before confirming it.

`textEnhancement` defaults to `.automatic`. When the Apple Foundation Models runtime and language are available, the panel offers an explicit action. It fixes capitalization and punctuation and removes hesitations and accidental repetitions. If the model adds words, reorders them or changes a digit, the panel keeps the original text and reports a failure. The check is not complete: a word that also appears elsewhere in the text can still be lost. Check names, times and negations before accepting. Use `.disabled` to remove the action or supply your own provider.

```swift
configuration.textEnhancement = .custom { text, locale in
  try await editor.proofread(text, locale: locale)
}
```

The custom function receives only text and locale. If it sends content off the device, explain that to your users before they opt in.

### Audio ownership

The default `maximumRecordingDuration` is 300 recorded seconds, excluding pauses. The panel keeps temporary mono PCM segments, plays them in order and encodes one AAC file only after confirmation. An interruption pauses the draft and never restarts the microphone automatically.

One capture or playback operation owns audio across the process. On iOS, iPadOS and Catalyst, `.automatic` uses `.playAndRecord` with Bluetooth hands-free support for capture and `.playback` for review. Both use the default mode. The package deactivates with `.notifyOthersOnDeactivation` and doesn't restore a previous category. Native macOS uses the input device without AVAudioSession.

If your app manages calls or music, use `.manual`. Configure and activate audio in your own coordinator. Deny an operation by returning `nil`.

```swift
configuration.audioSessionManagement = .manual { operation in
  guard let token = await audioCoordinator.acquire(operation) else {
    return nil
  }

  return AudioSessionGrant {
    await audioCoordinator.release(token)
  }
}
```

Use a fresh token per request. A cancelled request can complete after a new one. Deactivate a shared session only after its last grant returns. The release callback runs once, after the composer stops using that grant. Call `session.revokeAudioAccess()` when your app needs the device back. System microphone permission is still required.

## Tested systems

| System | Checked so far | Not checked yet |
| --- | --- | --- |
| iPhone, iOS 26.5 simulator | Unit and UI tests, large type, Reduce Motion, both appearances | |
| iPhone 15 Pro Max, iOS 27.3 | UI tests, live dictation, playback and scrubbing, animation hitches and energy use, an automated accessibility audit. By hand: a phone call during a recording and dictation in airplane mode | Bluetooth, VoiceOver |
| iPad, iPadOS 26.5 simulator | Unit tests, sending from the player. UI scenarios ran on an earlier build | A real device, a floating keyboard, Return and Escape on a hardware keyboard |
| Mac, macOS 27.3 | Unit tests, native build of the demo | A changing input device, sleep, VoiceOver |
| iOS 18.6 simulator and macOS 15 | Unit tests in CI | The panel on screen, live recording and the older speech path |
| iOS 16–17 and macOS 13–14 | Builds with these deployment targets | Everything at run time |
| Mac Catalyst | Release build | Run-time support is not claimed |

## Development

```sh
make format
make check
make test-mac
make test-ui
```

`make check` runs strict formatting checks, SwiftLint and simulator tests. To pick a different simulator, use `make test DESTINATION='platform=iOS Simulator,name=iPhone Air'`.
