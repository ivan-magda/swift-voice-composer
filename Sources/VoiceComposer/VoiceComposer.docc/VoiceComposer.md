# ``VoiceComposer``

A message composer with voice input for iPhone, iPad and Mac.

## Overview

VoiceComposer adds a panel where people dictate or type, check the result, and send it as text or as a recording. Speech recognition and the built-in proofreader run on the device.

![The panel with a dictated sentence, the Enhance button above it and the send button beside it.](panel.jpg)

In SwiftUI, the whole panel is one modifier:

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

In UIKit and AppKit, add a ``VoiceComposerView`` to your layout and set its delegate.

For an existing editor, use ``DictationSession`` to receive live text without presenting a panel or keeping a recording file. The separate `VoiceComposerProofreading` product lets you proofread typed or dictated text without a dictation session.

Nothing is sent automatically. If your app can't accept a result, throw an error, and the draft stays in the panel.

The package needs iOS 16, iPadOS 16 or macOS 13. The panel and its session run on the main actor. Proofreading runs off it unless you isolate your own function.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:AcceptingResults>

### Using the panel in an app

- <doc:UsingWithSwiftUI>
- <doc:UsingWithUIKitAndAppKit>
- ``SwiftUICore/View/voiceComposer(text:configuration:session:leading:trailing:onError:onSubmit:)``
- ``VoiceComposerView``
- ``VoiceComposerViewDelegate``

### Dictating into your own editor

- ``DictationModel``
- ``DictationSession``
- ``DictationError``

### Keeping a draft

- ``VoiceComposerSession``
- ``VoiceComposerPhase``

### Customizing the panel

- <doc:CustomizingThePanel>
- ``VoiceComposerConfiguration``
- ``SubmissionMode``
- ``SubmitButtonStyle``
- ``SubmitAction``
- ``VoiceComposerTheme``

### Results and errors

- ``VoiceComposerOutput``
- ``VoiceRecording``
- ``MessageFormat``
- ``VoiceComposerError``

### Speech and enhancement

- <doc:TranscribingAndEnhancing>
- ``TextEnhancement``

### Audio session

- <doc:SharingTheAudioSession>
- ``AudioSessionManagement``
- ``AudioSessionGrant``
- ``AudioOperation``

### Behavior

- <doc:HowItWorks>
