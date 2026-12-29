# Standalone dictation

Add local, live dictation for apps with their own editor. Keep the existing panel and its draft, review and submission behavior. [Architecture](Architecture.md) · [Integration guide](Guide.md) · [Example use case](https://github.com/swaraj-khan/pocketfire/issues/6#issuecomment-8120413692)

## Implementation checklist

Check a box when its result has been verified. Record device coverage separately.

- [x] **Design**. Review the package and the host integration. Keep model setup separate from microphone control. Pin the recognizer and locale across consent, retry and start.
- [x] **Device investigation**. Compare installed locales with module status in a signed iPhone app. Check an unreserved local language in airplane mode without initiating a download.
- [x] **Speech**. Separate checks, explicit installation and execution. Preserve typed errors and panel download progress. Verify model choice, cancellation and missing assets.
- [x] **Audio**. Share microphone ownership, sample conversion and draining. Keep storage, playback and export with the draft. Verify fileless capture, frame order, time limits and interruptions.
- [x] **Session**. Publish one state per screen. Verify start, stop, cancellation, final words, competing users and late events with scripted inputs.
- [x] **Integration**. Demonstrate an editable field, a language choice and explicit model setup on iOS and macOS. Update the guide, architecture and changelog.
- [x] **Verification**. Format and inspect changes, run strict lint, simulator and native Mac tests, build the demos and run the existing UI scenarios.
- [x] **Review**. Independently review the changes, triage findings and repeat affected checks.

## Automated verification

- Xcode 27.3, iPhone 18 Pro simulator on iOS 27.3. Strict lint and 159 package tests passed. The eight existing UI scenarios and the standalone editor scenario passed in separate runs.
- Native macOS 27.3.1. All 158 tests passed with the five-minute export benchmark enabled.
- Clean consumer apps built in Release on iOS, macOS and Mac Catalyst. The combined DocC site passed with warnings treated as errors.

## Review decisions

- Keep the demo open until the final words arrive. An isolated UI check held the recognizer in the finishing state and verified both the Done button and swipe dismissal.
- Check both recognizers for standalone availability. Before the correction, cancelling a lookup made supported languages appear unsupported. The panel still short-circuits cancelled startup.
- Keep the existing setup controls. While checking the model the demo replaces the installation actions with a progress indicator.

## Device evidence

- The package author confirmed the standalone demo worked on the iPhone 15 Pro Max running iOS 27.3.1 on 29 December 2026.
- On an iPhone 15 Pro Max running iOS 27.3.1 in airplane mode with Wi-Fi off, SpeechTranscriber listed en-GB as installed. AssetInventory reported supported. The unreserved module transcribed the demo fixture offline. Reserving en-GB changed its status to installed. Removing the temporary reservation restored the original set. Neither step used the microphone or requested installation.
- A separate signed run used the package with scripted microphone input from Station.m4a on the same iPhone. Both en-GB and en-US produced the full transcript. German needed setup. Reservations were unchanged.
- A macOS 27.3.1 probe found that installedLocales and module status can disagree. A bare language can also resolve to different regions across calls. A model selection must preserve the resolved locale.
- The host must invalidate pending setup when switching documents. Cancelling a running session alone cannot cancel a separate lookup owned by the host.

## Limits of device coverage

No further manual testing is planned for this release. The following scenarios remain unverified on hardware.

- Live dictation on a Mac.
- Preserving existing text and the last syllable during live dictation, including a phone call interrupting capture on iPhone.
- Progress and retry during a real model download. Automated tests simulate installation and cancellation.
- Legacy recognition on iOS 18, including longer takes.
