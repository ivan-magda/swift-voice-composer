# Architecture

VoiceComposer keeps its rules apart from its views. One state machine decides what can happen. Two native panels show the result.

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
    System --> Speech["Speech recognition"]
    System --> Enhancement["Text enhancement"]
```

| Layer | Folders in `Sources/VoiceComposer` |
| --- | --- |
| Rules and state | `Core` |
| Session and its services | `Session`, `Audio`, `Speech` |
| Shared visuals | `Presentation`, `Glow`, `TextMotion` |
| Native panels | `UIKit`, `AppKit` |
| SwiftUI wrapper | `SwiftUI` |

The Swift code is one module, so these boundaries are a convention. The compiler doesn't enforce them.

## State machine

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
    enhancing --> editing: Done, cancelled or failed
    editing --> reviewing: Restore the recording
    editing --> idle: Clear the text
    reviewing --> submitting: Confirm text or audio
    editing --> submitting: Confirm text
    submitting --> idle: Accepted
    submitting --> Previous: Rejected or export failed
```

- **Deleting** a draft returns to `idle` from any state except `submitting`. The diagram leaves it out.
- **`enhancing` and `submitting`** are layered over the stored stage. A rejected draft stays in `reviewing` or `editing`, wherever it was confirmed.
- **Text and audio become ready separately.** `reviewing` starts when capture stops, while the last words may still be on their way.
- **The recording can be restored** only until the first committed edit.

The rules live in [ComposerState.swift](../Sources/VoiceComposer/Core/State/ComposerState.swift), [ComposerTransitions.swift](../Sources/VoiceComposer/Core/State/ComposerTransitions.swift) and [ComposerEditing.swift](../Sources/VoiceComposer/Core/State/ComposerEditing.swift).
