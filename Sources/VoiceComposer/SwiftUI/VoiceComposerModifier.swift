import SwiftUI

extension View {
  /// Adds a panel for text and voice input at the bottom of this view.
  ///
  /// Apply it to the content area of a document, such as the scroll view of a chat. The content
  /// gets a bottom inset for the bar, and the transcript floats above it.
  ///
  /// ```swift
  /// MessagesList(messages: conversation.messages)
  ///   .voiceComposer(
  ///     text: $conversation.draft,
  ///     session: conversation.session,
  ///     onSubmit: conversation.accept
  ///   )
  /// ```
  ///
  /// Without a session, the draft lives as long as the identity of this view. If one view shows
  /// several documents, give each document its own session and binding. Changing only the binding
  /// or the handler doesn't switch the draft.
  ///
  /// The handler is chosen when the user taps the button, and preparing an audio file takes time.
  /// Capture the document in the handler. If you look up the selected document there, the result
  /// can go to another one.
  ///
  /// - Parameters:
  ///   - text: The text the user can edit. A transcript or an enhanced text appears here only after
  ///     the user edits it. If you change the text while a recording is open, the change waits
  ///     until that draft is accepted or discarded. Defaults to `nil`, which keeps the text in the
  ///     panel.
  ///   - configuration: The options of the panel. You can change them while a draft is open.
  ///     Defaults to the options of ``VoiceComposerConfiguration/init()``.
  ///   - session: The draft to show. Defaults to `nil`, which creates a draft for this view.
  ///   - leading: A control before the text field. It is hidden while the user records or reviews a
  ///     take, and in ``SubmissionMode/audioOnly``. Defaults to no control.
  ///   - trailing: A control after the text field, hidden in the same cases. Defaults to no
  ///     control.
  ///   - onError: Called on the main actor for problems inside the composer. The panel already
  ///     shows them to the user. Errors from `onSubmit` aren't included. Defaults to `nil`.
  ///   - onSubmit: Accepts the result on the main actor. Return after your app has stored or queued
  ///     it, and the draft is cleared. Throw an error to keep the draft. Copy an audio file before
  ///     you return, because it is temporary.
  /// - Returns: This view with the panel at the bottom.
  @preconcurrency @MainActor
  public func voiceComposer<Leading: View, Trailing: View>(
    text: Binding<String>? = nil,
    configuration: VoiceComposerConfiguration = .init(),
    session: VoiceComposerSession? = nil,
    @ViewBuilder leading: () -> Leading? = { Optional<EmptyView>.none },
    @ViewBuilder trailing: () -> Trailing? = { Optional<EmptyView>.none },
    onError: (@MainActor (VoiceComposerError) -> Void)? = nil,
    onSubmit: @escaping @MainActor (VoiceComposerOutput) async throws -> Void
  ) -> some View {
    let leading = leading()
    let trailing = trailing()

    return modifier(
      ComposerLayout { height in
        ComposerRepresentable(
          text: text ?? .constant(""),
          hasBinding: text != nil,
          height: height,
          configuration: configuration,
          session: session,
          leading: leading,
          trailing: trailing,
          onError: onError,
          onSubmit: onSubmit
        )
        .id(session.map(ObjectIdentifier.init))
        .transition(.identity)
      }
    )
  }
}

// MARK: - Document layout

private struct ComposerLayout<Panel: View>: ViewModifier {
  @State private var height: CGFloat = 0
  let panel: (Binding<CGFloat>) -> Panel

  func body(content: Content) -> some View {
    content
      .safeAreaInset(edge: .bottom, spacing: 0) {
        Color.clear.frame(height: height).allowsHitTesting(false)
      }
      .overlay {
        panel($height).ignoresSafeArea(.keyboard)
      }
  }
}
