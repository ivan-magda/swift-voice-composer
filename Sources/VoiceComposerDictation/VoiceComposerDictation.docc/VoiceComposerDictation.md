# ``VoiceComposerDictation``

Dictate into your app's editor with on-device speech recognition.

## Overview

Add the `VoiceComposerDictation` product to use dictation without linking the panel or proofreader. The `VoiceComposer` product also exposes these types.

```swift
import VoiceComposerDictation

let availability = await DictationModel.availability(for: locale)
```

Check ``DictationModel/availability(for:)`` when the user selects a language. Keep the returned model for your mic button. On older systems, `systemManaged` means the recognizer can operate locally but the system doesn't expose installation status.

If the model needs installation, show the resolved locale and ask the user before calling ``DictationModel/Installation/install(onProgress:)``. The system may retry a submitted request later. Checking the model and starting a ``DictationSession`` never request a download.

Call ``DictationSession/start(using:)`` on a tap. Each update replaces the entire dictated part of your draft. Call ``DictationSession/stop()`` to receive the final words or ``DictationSession/cancel()`` to ignore pending results. Cancel any app-owned model lookup separately when switching documents.

## Topics

### Dictating into your own editor

- ``SpeechRecognition``
- ``DictationModel``
- ``DictationSession``
- ``DictationError``

### Sharing the audio session

- ``AudioSessionManagement``
- ``AudioSessionGrant``
- ``AudioOperation``
- ``VoiceComposerError``
