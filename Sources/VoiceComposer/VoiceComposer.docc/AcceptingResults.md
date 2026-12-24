# Accepting results

Store the result before your handler returns, and throw an error to keep the draft.

## Return when the result is safe

When the user taps a submit button, the composer calls your handler with one ``VoiceComposerOutput``. In SwiftUI it's the `onSubmit` closure, in UIKit and AppKit it's ``VoiceComposerViewDelegate/voiceComposerView(_:submit:)``. Both run on the main actor.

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

What the handler does decides what happens to the draft:

- **It returns.** The draft is cleared. Return once your app has stored or queued the result, without waiting for the network.
- **It throws.** The draft stays, and the panel asks the user to try again. Your error isn't passed to the error handler. Don't throw after your app has accepted the result, or the user may send it twice.

Until then, the draft is locked: the user can't change it, and ``VoiceComposerSession/discard()`` does nothing.

## Copy the recording

``VoiceRecording/fileURL`` points to a temporary M4A file. The composer deletes it after your handler returns or throws, so copy the file inside the handler. For long recordings, copy off the main actor.

The file stays readable while the handler runs, even if the user leaves the screen.

If the composer can't prepare the file, it reports ``VoiceComposerError/exportFailed`` and doesn't call your handler.

## Send the result to the right document

Preparing an audio file takes time, and the user may open another chat meanwhile. Capture the document in the handler instead of looking up the selected one:

```swift
MessagesList(messages: conversation.messages)
  .voiceComposer(session: conversation.session, onSubmit: conversation.accept)
```

## Observe errors

The panel shows a message for every ``VoiceComposerError``, so you don't need to handle them. To log them, pass `onError` in SwiftUI or implement ``VoiceComposerViewDelegate/voiceComposerView(_:didEncounter:)``. Errors are reported only while a panel is on screen.
