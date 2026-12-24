# Using with SwiftUI

Bind the text, keep a draft across navigation, and add your own buttons.

## Bind the text

Pass a binding to read, save or prefill the text:

```swift
struct NoteView: View {
  @State private var draft = ""
  let save: @MainActor (VoiceComposerOutput) async throws -> Void

  var body: some View {
    ScrollView {
      Text("Trip notes")
    }
    .voiceComposer(text: $draft, onSubmit: save)
  }
}
```

The binding holds text that the user typed or edited. A transcript or an enhanced text appears there only after the user edits it.

If you change the text while a recording is open, the new text waits until that draft is accepted or discarded.

## Keep a draft across navigation

Without a session, the draft goes away together with the view. To keep it, create a ``VoiceComposerSession`` above the view that changes:

```swift
@MainActor
final class Conversation: ObservableObject {
  @Published var draft = ""
  let session = VoiceComposerSession()

  func accept(_ output: VoiceComposerOutput) async throws {
    // Store the result.
  }
}

struct ConversationView: View {
  @ObservedObject var conversation: Conversation

  var body: some View {
    MessagesList()
      .voiceComposer(
        text: $conversation.draft,
        session: conversation.session,
        onSubmit: conversation.accept
      )
  }
}
```

Use one session for each document in each window. Recording stops when the panel leaves the screen, and the user continues it with a new tap.

## Follow the state

A session is an `ObservableObject`. For example, ask before closing a screen with a draft:

```swift
struct CloseButton: View {
  @ObservedObject var session: VoiceComposerSession
  let close: () -> Void
  @State private var asks = false

  var body: some View {
    Button("Close") {
      session.pause()
      if session.hasDraft {
        asks = true
      } else {
        close()
      }
    }
    .confirmationDialog("Delete the draft?", isPresented: $asks) {
      Button("Delete", role: .destructive) {
        session.discard()
        close()
      }
    }
  }
}
```

``VoiceComposerSession/phase`` tells what the composer is doing. See <doc:HowItWorks>.

## Add your own buttons

Use `leading` and `trailing` to place controls beside the text field:

```swift
MessagesList()
  .voiceComposer(
    leading: {
      Button(action: attach) {
        Image(systemName: "paperclip")
      }
      .accessibilityLabel("Attach")
    },
    onSubmit: accept
  )
```

They are hidden while the user records or reviews a take. On the Mac they stand inside the card, so use controls without a background, up to 28 points tall.
