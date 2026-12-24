# Customizing the panel

Choose the formats your app accepts, the look of the buttons, and the colors.

## Choose the formats

Set ``VoiceComposerConfiguration/submissionMode`` to what your app can handle:

| Mode | What the user can do |
| --- | --- |
| ``SubmissionMode/textAndAudio(primary:)`` | Send text or a recording. The primary format gets the prominent button. |
| ``SubmissionMode/textOnly`` | Type or dictate, and send text. The recording is only for checking. |
| ``SubmissionMode/audioOnly`` | Record and send audio. There is no text field and no transcription. |

![Four panels with the same recording, one for each mode, with different submit buttons.](formats.jpg)

The default is text and audio, with text as the primary format. For a voice-first app, make audio primary:

```swift
var configuration = VoiceComposerConfiguration()
configuration.submissionMode = .textAndAudio(primary: .audio)
```

A draft keeps the formats it started with, so set the mode before the user starts.

## Adjust the buttons

For a notes app, change the wording from sending to saving, and add short titles:

```swift
configuration.submitAction = .save
configuration.submitButtonStyle = .titleAndIcon
```

These options change only how the panel looks. Your handler decides what happens to the result.

## Pick a theme

The panel follows the accent color of your app. Choose a built-in theme or your own colors:

```swift
configuration.theme = .intelligence // also .aurora, .sunset and .accent

configuration.theme = VoiceComposerTheme(
  tint: .teal,
  glow: [.mint, .cyan, .indigo]
)
```

![Four panels recording the same words in the intelligence, aurora, sunset and accent themes.](themes.jpg)

``VoiceComposerTheme/tint`` colors the main button, the played part of the waveform and the caret. White symbols appear on it, so keep the contrast at 4.5:1 or higher. ``VoiceComposerTheme/glow`` lists up to eight colors of the light. Recording stays red in every theme.

You can change the theme while a draft is open.

## Limit the length

Recording stops after 300 seconds by default, counting all takes without pauses. Change ``VoiceComposerConfiguration/maximumRecordingDuration`` to set another limit. The user can still send a recording that reached it.
