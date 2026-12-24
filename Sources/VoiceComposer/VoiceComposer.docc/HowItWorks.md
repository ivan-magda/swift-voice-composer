# How it works

The rules the panel follows, and what each phase of a draft means.

## Rules

1. **Nothing is sent automatically.** Your handler runs only when the user taps a submit button.
2. **One draft at a time.** A draft can have several takes, and they become one recording.
3. **Editing keeps only the text.** When the user changes the transcript, the recording is removed, because the two no longer match. Until the first change, the user can go back to the recording.
4. **Recording never resumes on its own.** After an interruption or a return to the screen, the user has to tap the microphone.
5. **A failure keeps the draft.** Sound and words that were captured stay, and the panel says what is missing.

## Phases

``VoiceComposerSession/phase`` shows where a draft is:

| Phase | What happens |
| --- | --- |
| ``VoiceComposerPhase/idle`` | There is no draft. |
| ``VoiceComposerPhase/preparing`` | A take is starting. The system may be asking for permission. |
| ``VoiceComposerPhase/recording`` | The microphone is on. |
| ``VoiceComposerPhase/finishing`` | Recording has stopped, and the last sound is being saved. |
| ``VoiceComposerPhase/reviewing`` | The user can play the recording, add a take, edit the text or send. |
| ``VoiceComposerPhase/editing`` | The draft is open as text. |
| ``VoiceComposerPhase/enhancing`` | The text is being proofread. |
| ``VoiceComposerPhase/submitting`` | The file is being prepared, or your handler is running. |

## Sessions and panels

A ``VoiceComposerSession`` owns the draft, and a panel shows it. One panel shows a session at a time. When a new panel appears with the same session, it takes the draft over from the previous one.

When a panel leaves the screen, recording and playback stop, and an unfinished enhancement is cancelled. A submission that already started goes on, and its handler still gets the result.

## Files

Takes are stored in the temporary directory. The composer encodes one audio file only when the user sends audio. It deletes its files when the draft is accepted or discarded, and removes files left by a crash the next time it is used. Drafts don't survive a relaunch.
