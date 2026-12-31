# Architecture

VoiceComposer keeps its rules apart from its views. One state machine decides what can happen in a panel draft. Two native panels show the result.

## Layers

A solid arrow points from a layer to the one it uses. Each build includes one native panel.

```mermaid
flowchart TD
    SwiftUI["SwiftUI<br/>.voiceComposer(...)"] --> UIKit["UIKit panel<br/>iPhone, iPad, Mac Catalyst"]
    SwiftUI --> AppKit["AppKit panel<br/>native Mac"]
    UIKit --> Visuals["Shared visuals<br/>glow, words, waveform"]
    AppKit --> Visuals
    UIKit --> Session["VoiceComposerSession<br/>event queue and effects"]
    AppKit --> Session
    Session --> State["ComposerState<br/>state machine"]
    Session --> Media["ComposerMedia<br/>internal protocol"]
    System["SystemMedia"] -.->|implements| Media
    System --> Audio["Audio<br/>capture, playback, files"]
    Host["App editor"] --> Dictation["DictationSession"]
    Host --> Model["DictationModel"]
    Model --> Engines["Speech engines and assets"]
    Engines --> AppleSpeech["Apple Speech"]
    Engines --> CustomSpeech["On-device adapter"]
    Dictation --> Capture["MicrophoneCapture"]
    Audio --> Capture
    System --> Speech["RecognitionAttempt and SpeechPipeline"]
    Dictation --> Speech
    Speech --> Engines
    System --> Proofreader["Proofreader"]
    Host --> Proofreader
    Proofreader --> Apple["Foundation Models"]
    Proofreader --> Custom["App function"]
```

| Layer | Folders in `Sources/VoiceComposer` |
| --- | --- |
| Rules and state | `Core` |
| Panel session and media adapter | `Session` |
| Shared visuals | `Presentation`, `Glow`, `TextMotion` |
| Native panels | `UIKit`, `AppKit` |
| SwiftUI wrapper | `SwiftUI` |

`VoiceComposer` uses two SwiftPM library products that apps can also link independently.

- `VoiceComposerDictation` owns the microphone, shared audio session, draft audio services and speech engines. Its `Session` folder contains `DictationSession` and the shared `RecognitionAttempt`. Audio and speech processing live in `Audio` and `Speech`. The panel calls these services through package-scoped APIs and re-exports the public dictation types for existing apps.
- `VoiceComposerProofreading` has no dependency on the panel, speech recognition or audio.

## Standalone proofreading

An app can call `Proofreader` directly. The panel's `SystemMedia` resolves the same proofreader for availability and execution. With `.automatic` it uses `configuration.defaultProofreader`, initially `.onDevice`. The panel's `.custom` case overrides that choice and `.disabled` hides the action.

Each call takes plain text and a locale. The selected engine handles the request from start to finish. The Apple model can retry with a plain string response, and both attempts must pass the same checks. Custom functions can opt into those checks. The editor owns the task, the draft revision and undo. In the panel, `VoiceComposerSession` cancels the task and `ComposerState` ignores results for an old request ID.

For the built-in panel engine, `DraftProofreading` identifies the current text’s languages off the main actor. It caches the result for one draft and preferred locale, cancels obsolete work and refreshes the panel when the result arrives. The same set of languages controls the offer and the request. A multilingual request checks model support for each language and skips language-specific hesitation removal in both the prompt and validation. Standalone callers continue to choose their locale.

## Standalone dictation

The host owns the text field. `SpeechRecognition` resolves the requested locale to an engine and a set of assets. It defaults to Apple Speech. A custom adapter receives PCM and reports complete transcript revisions. The pipeline publishes a single terminal event with the final text and optional locale. Custom proofreaders receive the common locale of takes that contributed words, falling back to the configured locale if the takes differ or lack a language.

`DictationModel` pins an engine and locale to a setup request or a usable model. Only an explicit installation can request a download for this workflow. The panel keeps its own automatic setup policy.

`DictationSession` serializes commands and callbacks on the main actor. It tags work with an attempt ID so cancelled work can't update a later take. A speech failure stops the microphone even while access is pending. The panel can keep recording when speech fails.

Both clients use one process-wide `AudioAccess` owner. `MicrophoneCapture` delivers mono PCM through the same conversion and duration limit. Only `DraftAudio` supplies storage and metering. The microphone cutoff precedes the last batch of samples. Once the converter drains, `RecognitionAttempt` closes speech input and waits for the final words with a progress-sensitive timeout.

## Panel state machine

```mermaid
stateDiagram-v2
    state "Previous state" as Previous

    [*] --> idle
    idle --> preparing: Tap the microphone
    idle --> editing: Type
    preparing --> recording: First audio arrives
    preparing --> idle: First take cancelled or failed
    preparing --> reviewing: Added take cancelled or failed
    recording --> finishing: Pause
    recording --> reviewing: Limit, failure or interruption
    finishing --> reviewing: Capture stops
    reviewing --> preparing: Add a take
    reviewing --> editing: Edit the transcript
    reviewing --> enhancing: Enhance
    editing --> enhancing: Enhance
    enhancing --> reviewing: No edit to the paused recording
    enhancing --> editing: Suggestion or return to existing editor
    editing --> reviewing: Restore the recording
    editing --> idle: Clear the text
    reviewing --> submitting: Confirm text or audio
    editing --> submitting: Confirm text
    submitting --> idle: Accepted
    submitting --> Previous: Rejected or export failed
```

- **Deleting** a draft returns to `idle` from any state except `submitting`. The diagram leaves it out.
- Enhance keeps the original stage while the request runs. Only a changed result enters the editor for a reveal. An identical result briefly sets a neutral status keyed to the request, so an earlier timer cannot dismiss newer feedback.
- **`enhancing` and `submitting`** are layered over the stored stage. A rejected draft stays in `reviewing` or `editing`, wherever it was confirmed.
- **Text and audio become ready separately.** `reviewing` starts when capture stops, while the last words may still be on their way.
- **The recording can be restored** only until the first committed edit.

The rules live in [ComposerState.swift](../Sources/VoiceComposer/Core/State/ComposerState.swift), [ComposerTransitions.swift](../Sources/VoiceComposer/Core/State/ComposerTransitions.swift) and [ComposerEditing.swift](../Sources/VoiceComposer/Core/State/ComposerEditing.swift).
