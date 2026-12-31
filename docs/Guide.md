# Integration guide

Everything beyond the [quick start](../README.md): keeping drafts, accepting results, themes, speech and audio ownership. For the internals, see [Architecture](Architecture.md).

- [Permissions](#permissions)
- [SwiftUI](#swiftui)
- [UIKit and AppKit](#uikit-and-appkit)
- [Accept a result](#accept-a-result)
- [Choose a workflow](#choose-a-workflow)
- [Themes](#themes)
- [Dictation without the panel](#dictation-without-the-panel)
- [Proofreading without the panel](#proofreading-without-the-panel)
- [Speech and enhancement](#speech-and-enhancement)
- [Audio ownership](#audio-ownership)
- [Tested systems](#tested-systems)

## Permissions

Add usage descriptions to your app target. Use wording that describes what your app does with the input.

| Key | When needed |
| --- | --- |
| `NSMicrophoneUsageDescription` | Recording and dictation |
| `NSSpeechRecognitionUsageDescription` | The `SFSpeechRecognizer` path, including on-device transcription on older systems |

For a sandboxed or hardened Mac app, including Catalyst, enable **Audio Input**. See the [sample entitlements](../Example/AudioInput.entitlements).

### Languages

The controls are in Arabic, Chinese (Simplified and Traditional), Dutch, English, French, German, Hindi, Indonesian, Italian, Japanese, Korean, Polish, Portuguese (Brazil), Russian, Spanish, Thai, Turkish, Ukrainian and Vietnamese.

The system picks one your app is localized in too. To let the panel use a language your app doesn't have, set `CFBundleAllowMixedLocalizations` to `YES`.

The panel keeps its left-to-right arrangement in a right-to-left app. The text itself runs from right to left.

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

The binding tracks ordinary editable text. Interim words and unedited suggestions stay inside the panel. If the app writes new text during recording or submission, the latest value waits until the current draft is accepted or discarded. The optional `leading` and `trailing` builders place your controls next to the field. [SwiftUI example](../Example/App/DemoWindow.swift)

## UIKit and AppKit

Add the self-sizing view to a vertical stack at the bottom of the document. Pass an ancestor that spans the space above the bar, so the floating transcript can receive taps and clicks. In UIKit, place the stack above the keyboard layout guide. [Complete native integration](../Example/App/Hosts/NativeDocument.swift)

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

**Copy the temporary M4A before returning.** The library keeps the file readable until the handler exits, including when the user switches documents. Perform the copy off the main actor and roll back partial writes on failure. The sample uses [an asynchronous copy](../Example/App/Documents/DemoRecording.swift) and an [in-memory outbox](../Example/App/Documents/DemoDocument.swift). Only the selected representation reaches the handler. Choosing text never exports audio.

SwiftUI's optional `onError` and the native delegate report `VoiceComposerError` separately. The app's own thrown error isn't sent back to it. Include `@unknown default` when switching over composer errors.

## Choose a workflow

Set `VoiceComposerConfiguration.submissionMode` before starting the draft.

| Mode | After pausing |
| --- | --- |
| `.textAndAudio(primary: .text)` | Both results can be sent. The primary one gets the filled button. Pass `.audio` for voice-first apps. |
| `.textOnly` | Dictate or type. Audio stays local to review. |
| `.audioOnly` | Record and play without an editor, speech permission or enhancement. |

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="demos/modes-dark-poster.jpg">
  <source media="(prefers-reduced-motion: reduce)" srcset="demos/modes-light-poster.jpg">
  <source media="(prefers-color-scheme: dark)" type="image/avif" srcset="demos/modes-dark.avif">
  <source type="image/avif" srcset="demos/modes-light.avif">
  <img src="demos/modes-light-poster.jpg" width="100%" alt="Four panels record and pause the same words, one for each submission mode">
</picture>

Use `submitAction = .save` for notes. The default is `.send`. Set `submitButtonStyle = .titleAndIcon` to add short titles where they fit. On the Mac, the secondary button always has one. A draft keeps the formats it started with. Changing the configuration can't silently add an output to that draft.

<picture>
  <source media="(prefers-reduced-motion: reduce) and (prefers-color-scheme: dark)" srcset="demos/buttons-dark-poster.jpg">
  <source media="(prefers-reduced-motion: reduce)" srcset="demos/buttons-light-poster.jpg">
  <source media="(prefers-color-scheme: dark)" type="image/avif" srcset="demos/buttons-dark.avif">
  <source type="image/avif" srcset="demos/buttons-light.avif">
  <img src="demos/buttons-light-poster.jpg" width="100%" alt="Four panels after a pause: icons or titles on the buttons, with arrows to send or checkmarks to save">
</picture>

## Themes

The panel follows your app's accent color by default. Pick a built-in theme or describe your own:

```swift
configuration.theme = .intelligence // also .aurora, .sunset and .accent
configuration.theme = VoiceComposerTheme(
  tint: .teal,
  glow: [.mint, .cyan, .indigo]
)
```

`tint` colors the primary action, the played part of the waveform and the caret. White symbols sit on it, so keep the contrast at 4.5:1 or higher. `glow` lists up to eight colors that flow around the card and through new words and the live waveform. Leave it empty to derive the light from the main color. Recording stays red in every theme. You can change the theme while a draft is open.

## Dictation without the panel

For an editor with its own controls, add the `VoiceComposerDictation` product and `import VoiceComposerDictation`. It works without linking the panel or proofreader. If your app already imports `VoiceComposer`, keep that import. Both products provide the same dictation types.

Use `DictationSession` with your own editor. A session transcribes one take at a time. The package keeps no recording file for that take. Your app controls insertion, editing, sending and any download prompt. See the [standalone example](../Example/App/Hosts/StandaloneDictation.swift) for a complete SwiftUI screen.

### Choose a language

Check the model when the screen appears or the user changes language. A check doesn't ask for permissions, reserve a language or initiate a download. Keep the returned model for the mic button. The system can suggest another region, so display the resolved `locale`. Pass a specific locale such as `de-DE` when the region matters.

```swift
let availability = await DictationModel.availability(for: locale)
```

| Result | What to do |
| --- | --- |
| `.installed(let model)` | Enable dictation with this model. |
| `.systemManaged(let model)` | Older systems support on-device recognition but don't expose installation status. Enable the mic if your app accepts that limitation. |
| `.installationRequired(let installation)` | Ask before setup. The system may need to download assets. |
| `.installationPending(let installation)` | A download is underway or deferred. Call `await installation.availability()` to check the same model without starting a retry. |
| `.unsupported` | Offer another language. |
| `.unavailable` | On-device recognition is unavailable. Let the user retry later. |

Only an explicit call to `installation.install()` requests installation for standalone dictation. Check your network policy again after consent. Use the returned model for the next tap.

```swift
let model = try await installation.install { fraction in
  // Update your progress indicator on the main actor, from 0 to 1.
}
```

On version 26 and later the standalone API uses SpeechAnalyzer. Unlike the panel, an installation won't replace another language when your app reaches its reservation limit. If you manage reservations, [release a locale](https://developer.apple.com/documentation/speech/assetinventory/release%28reservedlocale%3A%29) your app no longer needs before retrying. Apple may [retry an approved download](https://developer.apple.com/documentation/speech/assetinstallationrequest/downloadandinstall%28%29) later. Cancelling your task cannot guarantee that a transfer already handed to the system stops.

### Start and stop

Keep one session per editor. A new session is idle. Start only on a user action with the model you selected. Starting checks the same model again and never installs missing assets. It uses the permissions described [above](#permissions).

```swift
@StateObject private var session = DictationSession()

// In your mic button's action, when the model is ready:
session.start(using: model)

// In your stop button's action:
session.stop()
```

Observe `session.state` or subscribe to `session.$state` in UIKit and AppKit. Each snapshot contains the **entire dictated text for this take**. Replace the previous dictated range. Appending every update duplicates words. Preserve the initial draft separately, and end dictation before allowing unrelated edits to replace that range.

- `.preparing` waits for access and input. A second start is ignored. Stopping here cancels the start.
- `.listening(text)` begins with the first samples. The recognizer may revise or retract words.
- `.finishing(text)` accepts no more speech from the user. The last words are still being processed.
- `.finished(text, reason:)` contains the final text, possibly empty. The reason distinguishes stop, the duration limit and interruption. The microphone never resumes automatically.
- `.failed(error, partialText:)` preserves the available words for review. A gap in the captured audio counts as a failure even if the take also reaches its duration limit. Check availability again after `.modelNotInstalled`. Handle future error cases with `@unknown default`.

`cancel()` returns to `.idle` and ignores late results. Cancel any app-owned lookup or setup task separately when changing editors or dismissing the screen. A completed lookup should never open the microphone on its own.

In a multiwindow app, call `stop()` when the editor’s scene enters the background. The app can stay active in another window. The [demo window](../Example/App/DemoWindow.swift) passes its `scenePhase` into the sheet explicitly for iOS 16. On macOS the [editor](../Example/App/Hosts/StandaloneDictation.swift) also stops when its own window is minimized. Other windows can keep working.

The session shares [audio ownership](#audio-ownership) with the panel. Its `maximumDuration` defaults to 300 seconds per take. This is a ceiling, and older recognizers may stop earlier. Pass `audioSessionManagement:` to use your app's audio coordinator.

## Proofreading without the panel

Add the `VoiceComposerProofreading` product to your app target. It works with plain text from any editor and needs no microphone or speech permissions. You can use it without linking `VoiceComposer`.

```swift
import VoiceComposerProofreading

let proofreader = Proofreader.onDevice
let canProofread = proofreader.isAvailable(for: locale)
```

Use `canProofread` to enable a button. Check `availability(for:)` if you want to explain why it's disabled. Both checks and the request default to `Locale.current`. Dictation and proofreading support different languages, so check them independently.

| Availability | What to do |
| --- | --- |
| `.available` | Offer proofreading. The request checks again before it starts. |
| `.unsupportedLocale` | Offer another language. |
| `.unsupportedSystem`, `.unsupportedDevice` | Hide the on-device option. It requires iOS or macOS 26 or later and a compatible device. |
| `.intelligenceDisabled` | Let the user know Apple Intelligence is off. |
| `.modelNotReady`, `.unavailable` | Check again later. |

When the user asks for a correction, keep a revision ID that changes with the document, text or language. Cancel the task when the user edits or switches documents. Apply the result only to the revision you submitted.

```swift
let revision = draftRevision
let corrected = try await proofreader.proofread(draft, locale: locale)

try Task.checkCancellation()
guard revision == draftRevision else {
  return
}

draft = corrected
```

An unchanged result is a success. Blank input returns unchanged without calling the engine. Handle `CancellationError` quietly. For `ProofreadingError.unavailable`, check availability again. For `.textTooLong`, offer to check a shorter passage. Keep the original if generation fails (`.generationFailed`) or the result fails validation (`.invalidResult`).

### Use your own service

Choose a custom proofreader explicitly. The on-device engine never switches to a server. A custom engine works independently of Apple Intelligence, including on older systems. If your service sends text off the device, tell users before they opt in.

```swift
let proofreader = Proofreader.custom(
  availability: { locale in
    supportedLocales.contains(locale) ? .available : .unsupportedLocale
  }
) { text, locale in
  try await api.proofread(text, locale: locale)
}
```

Here `supportedLocales` is the set of locales your service accepts and `api` is your client. The closures are `@Sendable`. The optional availability check runs synchronously, so use local state and avoid network requests. It defaults to `.available`. Errors thrown by the service reach the caller.

By default, custom proofreading rejects only blank responses. Pass `validation: .preserveWords` to apply the same checks as the Apple engine. These checks compare word order, digits and signs at the start of numbers. For example, “3 pm” can become “3pm” but not “3am”. The check allows hyphens in Latin identifiers such as “Café-12” and keeps the minus in “-5”. It accepts “5-3” as “5−3” but rejects joining those digits into “53”.

The checks allow punctuation and capitalization changes, and removal of repeated words and hesitations in the selected language. They reject many spelling corrections, including “recieved” to “received”. They can still miss a lost negation if it appears elsewhere in the text. Review the suggestion before sending.

## Speech and enhancement

The default Apple recognizer doesn't detect the spoken language. It uses `configuration.locale`, which defaults to `Locale.current`. Many people speak a language other than their device's: with a US English locale, Russian speech goes to the English recognizer and comes out as nonsense. If that can happen in your app, let people choose the language and set the locale before recording:

```swift
configuration.locale = Locale(identifier: "ru-RU")
```

On version 26 and later the package checks Apple SpeechAnalyzer modules and language assets. The first time someone dictates in a language, the system may need to download a model. The panel says that it's downloading and shows the percent. Recording doesn't wait for it, and the words appear when the model is ready. Older systems use SFSpeechRecognizer with on-device recognition required. The library doesn't fall back to server recognition. Missing or failed transcription leaves audio available when allowed. If recognition fails without any words, the panel reports that transcription is unavailable. If words remain, review them before confirming.

### Choose an on-device recognizer

The panel and your own editor can use the same `SpeechRecognition` value. The default is `.apple`. An adapter can provide another value, for example for languages that Apple Speech doesn't support on this device.

```swift
func configure(_ recognizer: SpeechRecognition, locale: Locale) async {
  var configuration = VoiceComposerConfiguration()
  configuration.locale = locale
  configuration.speechRecognition = recognizer

  let availability = await DictationModel.availability(for: locale, using: recognizer)
  // Use the same availability cases and installation flow as above in your editor.
}
```

The panel uses the selected engine from the next take and can start installing its files while it records. Audio-only mode skips recognition entirely. Checking availability or starting standalone dictation never starts a download. Your app calls `install()` after consent. A missing model at start requires a new availability check. Neither workflow silently switches between a custom engine and Apple.

An engine that identifies a language can report it with the transcript. Read `session.detectedLocale` when the standalone session reaches `.finished`. Cancellation and the next start clear it. Custom proofreaders receive that locale when all takes that contributed words agree. Otherwise they receive the configured locale.

To implement an adapter, use `SpeechRecognition.custom` to resolve one configuration without side effects. Bind the model's status, installation and recognition functions to the same assets. Consume the mono Float stream at `audio.sampleRate` on device, report each revision as a complete replacement and return the final string after draining input. Honor cancellation and keep synchronous decoding off the main actor. The adapter receives microphone samples, so only install one you trust.

### Use TinyASR

Link [VoiceComposerTinyASR](https://github.com/ivan-magda/swift-voice-composer-tinyasr) alongside `VoiceComposer` or `VoiceComposerDictation`. For the panel, set `configuration.speechRecognition = .tinyASR()`. For a standalone editor, check availability first.

```swift
import VoiceComposerDictation
import VoiceComposerTinyASR

let recognition = SpeechRecognition.tinyASR(languages: ["ru", "en"])
let availability = await DictationModel.availability(using: recognition)
```

The default candidate set is English, Russian and Ukrainian. Automatic mode identifies one language per take and can revise early words when it switches. It may transcribe English names phonetically inside a Russian sentence. Use `.tinyASR(language: "uk")` to skip detection. Fixed mode needs about 35 MB to download the first time and automatic mode needs about 39 MB. Audio stays on the device. See the [demo setup](../Example/README.md#try-tinyasr).

### Enhance text

With `textEnhancement = .automatic` (the default), the panel uses `configuration.defaultProofreader`. It starts with `.onDevice`. The built-in engine identifies languages locally from the current draft after dictation and edits. It uses the configured region when the language and script match. While the check runs you can still edit or send the draft.

Enhance appears when the Apple model is available for every language identified in the draft. For example, an English and German message can qualify when both languages are supported. The model receives the entire message in one request. A supported language pair still might produce no changes.

Detection is an estimate. The panel hides Enhance for uncertain text such as “OK”. It tries to ignore isolated names and product terms in another script. A short capitalized phrase can look like a name. It can also miss a switch between languages that share a script, especially without punctuation. Custom proofreaders skip detection and decide availability themselves.

The Apple model fixes capitalization and punctuation and removes accidental repetitions. For a single language it can also remove hesitations. In a multilingual draft it keeps words such as German “um” that could sound like a hesitation in English. The [word and digit checks](#proofreading-without-the-panel) help catch unintended edits. On failure the panel keeps the original and reports `.enhancementFailed`.

While a request runs, the button shows progress and lets the user cancel. If the result is identical, the panel briefly shows “No changes made”. The recording stays in the player or the editor keeps its selection and any previous Undo. Only a change opens the editor and animates the suggestion.

To share a custom proofreader with your editor, link both products and pass the same value to the panel. Update the configuration when your service's availability changes.

```swift
import VoiceComposer
import VoiceComposerProofreading

configuration.defaultProofreader = proofreader
```

Use `textEnhancement = .disabled` to hide Enhance. The existing `.custom` option overrides `defaultProofreader` and accepts any nonblank response. Switch back to `.automatic` to use the configured default again.

```swift
configuration.textEnhancement = .custom { text, locale in
  try await editor.proofread(text, locale: locale)
}
```

## Audio ownership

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

Use a fresh token per request. A cancelled request can complete after a new one. Deactivate a shared session only after its last grant returns. The release callback runs once per grant. System microphone permission is still required.

When your app needs audio back, call `revokeAudioAccess()` on a `VoiceComposerSession`. For a `DictationSession`, call `stop()` to keep the last words or `cancel()` to discard the take. In either case, wait for the grant's release callback before reusing the audio session.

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
