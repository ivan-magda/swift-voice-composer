# Replay short dictation clips

This developer experiment for [#12](https://github.com/ivan-magda/swift-voice-composer/issues/12)
compares on-device Apple Speech with TinyASR. The Xcode project lives outside the package graph.
Only the experiment links the native library and bundles the recordings and weights.

## Prepare

Use Xcode 26 or later, XcodeGen, and macOS 26 or iOS 26 or later. From this directory run

```sh
./prepare.sh
./samples.sh
xcodegen generate
```

`prepare.sh` fetches a pinned [TinyASRSwift checkout](https://github.com/cayde-6/TinyASRSwift/tree/706a0c8591e524e80a542babc6b07658ccfcd8cb)
and verifies the [EN/RU/UK, Silero VAD and TinyLID files](https://huggingface.co/TelegramMessenger/TinyASR/tree/0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239/models)
(about 39 MB compressed). Subsequent runs reuse the local files.

`samples.sh` uses ffmpeg and the Milena and Samantha voices in macOS to generate smoke tests.
Skip this step for your own corpus. Put each mono 24 kHz WAV (up to 30 seconds) and its UTF-8
reference in `Assets/clips`, for example `ru-name.wav` and `ru-name.txt`. Use a unique name
beginning with `ru-`, `en-` or `uk-`. Cut immediately after the last word to test abrupt stops.
The WAV files, references and models stay out of Git. Keep only the intended inputs in `Assets`
because Xcode copies the whole folder to the phone.

## Run on Mac

```sh
xcodebuild build -project TinyReplay.xcodeproj -scheme TinyReplayMac \
  -destination 'platform=macOS' -configuration Release \
  -derivedDataPath .build ENABLE_TESTABILITY=YES
for mode in apple tiny auto file; do
  .build/Build/Products/Release/TinyReplayMac "$mode" > ".build/$mode.tsv"
done
```

The streaming modes use VoiceComposer's internal `SpeechPipeline` and `RecognitionAttempt`.
For Release, pass `ENABLE_TESTABILITY=YES` on the command line so Xcode also applies it to
the package. This keeps the experiment out of the public API.

## Run on one iPhone

1. Open `TinyReplay.xcodeproj`, select your team and run the TinyReplay scheme in Debug
   for a smoke test. Run Apple first. If a model is missing, use the demo app's standalone
   dictation screen to install the language in advance. The pilot never requests a download.
2. For measurements, use the same Release build for every mode. With your signing team
   and device selected, build from this directory using the command below. Install the resulting
   app from `.build/Build/Products/Release-iphoneos` in Xcode's Devices and Simulators window.
   The generated scheme's default Profile action omits the testability override.

   ```sh
   xcodebuild build -project TinyReplay.xcodeproj -scheme TinyReplay \
     -destination "platform=iOS,id=$DEVICE_ID" -configuration Release \
     -derivedDataPath .build ENABLE_TESTABILITY=YES DEVELOPMENT_TEAM="$TEAM_ID"
   ```

3. Turn on airplane mode, disable Wi-Fi, keep the app foregrounded and use USB for profiling.
   Choose a mode, tap Run, then share the tab-separated results. Reports include transcripts.
   Relaunch between modes and rotate their order across runs. Record device, OS, peak memory
   and energy with Instruments. Report cold and warm runs separately.

## Read the results

| Mode | Input and finalization |
| --- | --- |
| `apple` | Request ru-RU, en-US or uk-UA. Check the actual Apple module and locale in the route column. |
| `tiny` | Use the clip's language, drain the 24 to 16 kHz converter, then finish the live session. |
| `auto` | Start in Russian. Ask TinyLID once after about three seconds of audio or at the end of a shorter clip. Replay the prefix if the language changes. Below 0.6 confidence or without a decision, keep Russian and label the fallback. |
| `file` | Decode the same clip separately in its fixed language with full context. |

Streaming modes feed 100 ms batches in real time, including a short last batch.
`first_ms` starts at playback time zero after setup and ends at the first nonempty text,
which can still change. `final_ms` runs from closing input to the final text. In file mode
it measures the independent decoding pass on converted PCM. For a second pass after live
recognition, add its cost to live finalization.

Compare matching successful clips. Report errors and timeouts separately. Divide total
word edits by total reference words for corpus WER. Scoring lowercases text and splits
on nonletters and nondigits. Inspect numeric formatting and mixed-language terms by hand.
For example, `07:00` and `семь часов` score differently. Compare `last_token_match` between
`tiny` and `file` and check the transcript before counting a recovered or lost word.
Score language choice separately from text accuracy. The auto trial selects one main
language and does not switch at every foreign word.
