import SwiftUI
import VoiceComposer

struct ContentView: View {
  private enum Integration: Hashable {
    case basic
    case managed
    case native
  }

  @State private var integration = Integration.basic
  @StateObject private var session = VoiceComposerSession()
  @StateObject private var inbox = Inbox()

  var body: some View {
    VStack(spacing: 16) {
      Picker("Integration", selection: $integration) {
        Text("Default").tag(Integration.basic)
        Text("Session").tag(Integration.managed)
        Text("Native").tag(Integration.native)
      }
      .pickerStyle(.segmented)
      .padding(.horizontal)

      Text(inbox.result)
        .lineLimit(4)
        .padding(.horizontal)

      switch integration {
      case .basic:
        Color.clear.voiceComposer(onSubmit: inbox.accept)
      case .managed:
        Color.clear.voiceComposer(text: $inbox.draft, session: session, onSubmit: inbox.accept)
      case .native:
        NativePanel(session: session, inbox: inbox)
      }
    }
  }
}
