import SwiftUI

extension View {
  /// Places a native text and voice input panel at the bottom of this document.
  ///
  /// Apply this to the document's content area, such as a chat's scroll view.
  /// The panel reserves space for the editor and floats its transcript above it.
  ///
  /// Without a session, the draft belongs to this modifier's SwiftUI identity.
  /// Reusing a detail view and changing only the handler or binding does not
  /// switch the draft. For multiple conversations, keep one session per
  /// conversation in each window, outside the replaceable detail view.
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
  /// Bind to the conversation itself and capture its receiver at confirmation.
  /// Looking up the current selection inside the handler can route a delayed
  /// audio export to a different conversation.
  ///
  /// - Parameters:
  ///   - text: This document's editable draft. Use a separate binding for each document.
  ///     Interim speech and unaccepted suggestions stay in the panel.
  ///   - configuration: The permitted formats, submission style, and audio options.
  ///   - session: A session retained by this document in this window. Pass a different
  ///     session when switching documents, or omit it for a view-owned draft.
  ///   - leading: An optional accessory before the editor.
  ///   - trailing: An optional accessory after the editor.
  ///   - onError: Receives component errors, excluding errors thrown by `onSubmit`.
  ///   - onSubmit: Accepts one explicitly confirmed result. Copy an audio file before
  ///     returning. Throw on failure to keep the draft available for a manual retry.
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
