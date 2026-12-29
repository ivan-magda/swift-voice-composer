# Sharing the audio session

Let the composer manage audio, or keep control when your app also handles calls or music.

## Let the composer manage audio

By default, the composer activates `AVAudioSession` when the user records or plays a draft, and deactivates it afterward. Other apps are notified, so their music can resume. Your previous category isn't restored.

This suits apps that don't use audio themselves. Native macOS has no shared audio session, so there is nothing to set up.

## Manage audio yourself

If your app has calls or its own player, use ``AudioSessionManagement/manual(_:)``. The composer asks you before every take and every start of playback:

```swift
configuration.audioSessionManagement = .manual { operation in
  guard let token = await audioCoordinator.acquire(operation) else {
    return nil
  }

  return AudioSessionGrant {
    await audioCoordinator.release(token)
  }
}
```

Activate your session for the ``AudioOperation`` and return a new ``AudioSessionGrant``. Return `nil` to refuse, for example during a call. The panel then says that audio isn't available.

Both closures run on the main actor. The composer calls the release closure once for each grant, after it stops using audio.

Requests can overlap: if the user cancels a take and starts another, the first request may finish later. Count the grants, and deactivate the session only when the last one is released.

## Take audio back

For the panel, call ``VoiceComposerSession/revokeAudioAccess()``. Recording or playback stops, and the draft stays.

For standalone dictation, call ``DictationSession/stop()`` to keep the last words or ``DictationSession/cancel()`` to discard the take. In either workflow, wait until your release closure is called before you use the audio session for something else.

## What interrupts a recording

The composer stops recording and reports ``VoiceComposerError/recordingInterrupted`` when:

- another app or a phone call takes over audio
- the microphone changes, for example when a headset disconnects
- the app moves to the background on iOS
- the Mac goes to sleep

The sound recorded so far stays in the draft. The user decides whether to continue.

Only one composer in the app can use audio at a time. Starting a second recording reports ``VoiceComposerError/microphoneBusy``.
