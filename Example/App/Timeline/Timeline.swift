import SwiftUI
import VoiceComposer

/// Both integrations render the same content above the input panel.
struct Timeline: View {
  @ObservedObject var document: DemoDocument
  @ObservedObject var session: VoiceComposerSession
  @StateObject private var player = DemoPlayer()

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollViewReader { scroll in
      ScrollView {
        VStack(spacing: 16) {
          if document.kind == .chat {
            ChatPreview()
          } else {
            NotesPreview()
          }

          ForEach(document.entries) { entry in
            TimelineEntry(kind: document.kind, entry: entry, player: player)
              .id(entry.id)
              .disabled(session.phase != .idle && session.phase != .editing)
          }
        }
        .frame(maxWidth: 600)
        .padding(20)
        .frame(maxWidth: .infinity)
      }
      .modifier(NewestMessageAnchor(enabled: document.kind == .chat))
      .scrollDismissesKeyboard(.interactively)
      .accessibilityIdentifier("demo.timeline")
      .task(id: document.entries.last?.id) {
        guard let last = document.entries.last else {
          return
        }

        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
          scroll.scrollTo(last.id, anchor: .bottom)
        }
      }
    }
    .task(id: session.phase) {
      if session.phase != .idle && session.phase != .editing {
        player.stop()
      }
    }
    .onDisappear(perform: player.stop)
    .alert("Couldn’t play this recording.", isPresented: $player.failed) {
      Button("OK", role: .cancel) {}
    }
  }
}

/// A chat rests on its newest message, also while the panel below changes its height.
private struct NewestMessageAnchor: ViewModifier {
  let enabled: Bool

  func body(content: Content) -> some View {
    if #available(iOS 17, macOS 14, *) {
      content.defaultScrollAnchor(enabled ? .bottom : nil)
    } else {
      content
    }
  }
}
