# Voice Composer demo

Open [VoiceComposerDemo.xcodeproj](VoiceComposerDemo.xcodeproj) in Xcode 26 or later. The project uses the package in the parent directory.

| Scheme | Destination |
| --- | --- |
| `VoiceComposerDemo` | iPhone or iPad simulator, signed device, or My Mac (Mac Catalyst) for compatibility checks |
| `VoiceComposerDemoMac` | My Mac for the native AppKit build |

Select a signing team to run on a physical iPhone or iPad. The project includes the microphone and speech usage descriptions and [Mac audio input entitlements](AudioInput.entitlements).

## Try a draft

1. Run Debug. **Sample** uses [synthesized speech](App/Fixtures/Station.m4a), scripted timing, and a fixed example edit. It requires no microphone or language model. Tap the microphone, wait about three seconds, then pause.
2. Play the audio while the last word is still arriving. Select **Audio** to send the recording, or keep **Text** to send the transcript. Nothing leaves the demo.
3. Try again and choose the enhancement action. Return to the recording and add another phrase. The sample has three sentences. Each take includes a complete sentence even if you pause early. Waiting adds silence until the sample pauses at 15 seconds.
4. Switch to **Notes** to save a draft. Switch back to **Chat** to recover the first draft. Each document in each window owns a session. Entries live in memory, and the demo copies accepted recordings to temporary files before returning from the handler.

Use the sliders menu on an empty draft to choose the primary format or a single one, and to show button titles. The same menu switches between [SwiftUI](App/DemoWindow.swift) and the [native delegate](App/Hosts/NativeDocument.swift). In SwiftUI Notes the calendar button starts an empty draft with today’s date through a text binding. To exercise the retry path, enable **Reject next submission**.

Use **Sample → Use microphone** for live input. The sliders menu then lets you choose the system language, US English, or Russian. Recognition and built-in text enhancement depend on the device and available models. Release builds always use live input.

## Dictate into your own field

Open the sliders menu and choose **Standalone dictation**. This [SwiftUI example](App/Hosts/StandaloneDictation.swift) uses the real microphone even when the panel is set to **Sample**.

1. Type the first few words of a note. Choose the system language, US English, German, or Russian. The button shows the language and region the system selected.
2. If a model needs setup, choose **Install** and confirm. The system may download speech data. For a pending installation, **Check again** checks the same model without requesting a download.
3. Choose **Dictate** and speak. The field keeps your original text as the recognizer revises the words that follow it. Choose **Stop dictation**, wait for the last words, then edit the note.

**Done** closes the sheet. The text stays in this window, separate from Chat and Notes, until you close the window.

## Try TinyASR

The checked-in project uses Apple Speech. For a second project with both engines, put the
[adapter](https://github.com/ivan-magda/swift-voice-composer-tinyasr) next to this checkout
and run these commands from `Example` with XcodeGen installed. Keep the main checkout
directory named `swift-voice-composer` so Xcode can match it to the adapter dependency.
While the adapter PR is open, check out its `feature/tinyasr` branch.

```sh
VOICE_COMPOSER_TINYASR_PATH=../../swift-voice-composer-tinyasr xcodegen generate -s tinyasr.yml
open VoiceComposerTinyDemo.xcodeproj
```

Set `VOICE_COMPOSER_TINYASR_PATH` to your adapter checkout if it lives elsewhere.
Use the same iOS or native Mac scheme as above. The optional project disables Mac Catalyst
because the TinyASR binary has no Catalyst slice. Only the optional Mac project adds
the outgoing network entitlement needed for the download. Automatic mode downloads
about 39 MB and fixed mode about 35 MB on an empty cache.

- **Panel** — Switch to **Use microphone** in Debug. In the sliders menu, choose
  **Recognition → TinyASR** on an empty draft. The menu shows the maximum download size
  before you select TinyASR. The first recording downloads any missing files and shows
  progress. Chat and Notes keep separate settings.
- **Standalone dictation** — Open the sheet and choose **Recognition → TinyASR** there.
  Choose **Install TinyASR** if needed. The confirmation shows the full download size for
  the selected mode. Both the panel and the editor reuse files already installed by the
  other. Tap **Dictate** after installation. The sheet reports the detected language after
  the take when available.

Both start with Apple Speech. Selecting TinyASR defaults to **Auto-detect** for English,
Russian and Ukrainian. To keep a specific language throughout a take, change
**Speech language**. Auto-detect chooses one main language per take. In a Russian sentence,
English names may come out in Cyrillic.

## Reproduce a scenario

Pass arguments under **Edit Scheme → Run → Arguments**. For example, `-notes -native -direct -record` opens Notes with native controls and starts the prerecorded sample.

| Debug argument | Effect |
| --- | --- |
| `-alternate` | Try a separate recording from an existing UIKit text field. The selected word and focus return after acceptance or deletion. |
| `-notes` | Open Notes instead of Chat |
| `-native` | Install the native panel directly |
| `-direct`, `-audio-first`, `-text-only`, `-audio-only` | Select one submission mode |
| `-theme accent`, `intelligence`, `aurora`, `sunset` | Select the color theme. The demo starts with `intelligence` |
| `-slow-model` | Pretend to download a speech model during the first take, for about ten seconds |
| `-manual-model` | In the standard demo, hold the first sample until you pause. The download stays at 40% until you choose **Sample → Finish download**. |
| `-slow-accept` | Take two seconds to accept or reject a result |
| `-fail-first` | Reject the first result in each document |
| `-record` | Start the scripted sample on appearance |
| `-live` | Select the real microphone. Recording always requires a tap, even with `-record`. |

The Xcode project is checked in. After adding source files, run `xcodegen generate` from this directory to rebuild it from [project.yml](project.yml).
