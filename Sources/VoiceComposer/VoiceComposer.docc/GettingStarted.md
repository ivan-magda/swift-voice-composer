# Getting started

Add the package, describe why you need the microphone, and handle the result.

## Add the package

You need Xcode 26 or later. In Xcode, choose **File > Add Package Dependencies** and enter `https://github.com/ivan-magda/swift-voice-composer`. In a `Package.swift`, add the dependency and the `VoiceComposer` product:

```swift
dependencies: [
  .package(url: "https://github.com/ivan-magda/swift-voice-composer", from: "1.3.0"),
],
targets: [
  .target(name: "MyApp", dependencies: [
    .product(name: "VoiceComposer", package: "swift-voice-composer"),
  ]),
]
```

## Describe the permissions

Add these keys to the Info.plist of your app and say what your app does with the input:

| Key | Needed for |
| --- | --- |
| `NSMicrophoneUsageDescription` | Recording |
| `NSSpeechRecognitionUsageDescription` | Transcription with `SFSpeechRecognizer`, which older systems use |

A sandboxed or hardened Mac app also needs the **Audio Input** capability.

The system asks the user when they start the first recording. If a key is missing or the user refuses, the panel explains the problem and reports a `VoiceComposerError`.

## Add the panel

Apply the modifier to the content of your screen, such as a list of messages:

```swift
import SwiftUI
import VoiceComposer

struct ChatView: View {
  let outbox: Outbox

  var body: some View {
    MessagesList()
      .voiceComposer { output in
        switch output {
        case .text(let text):
          try await outbox.enqueue(text)
        case .audio(let recording):
          try await outbox.copyAndEnqueue(recording.fileURL, duration: recording.duration)
        }
      }
  }
}
```

Here `outbox` stands for your own code. The recording is a temporary file, so copy it before the closure returns. See <doc:AcceptingResults>.

## Set the language

Apple Speech uses the current locale unless you set another one. The built-in proofreader identifies languages from the current text. A speech engine can also report the spoken language to a custom proofreader.

```swift
var configuration = VoiceComposerConfiguration()
configuration.locale = Locale(identifier: "ru-RU")
```

If people may speak a language other than their device's, let them choose it. See <doc:TranscribingAndEnhancing>.
