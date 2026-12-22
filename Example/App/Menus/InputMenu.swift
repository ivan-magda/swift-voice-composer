#if DEBUG
  import SwiftUI
  import VoiceComposer

  struct InputMenu: View {
    @ObservedObject var document: DemoDocument
    @ObservedObject var session: VoiceComposerSession

    var body: some View {
      Menu {
        if document.usesSample {
          Text("Sample audio and scripted words. The microphone is off.")
        } else {
          Text("Use this device’s microphone to record your voice.")
        }

        Button(action: document.toggleInput) {
          if document.usesSample {
            Label("Use microphone", systemImage: "mic")
          } else {
            Label("Use sample", systemImage: "waveform")
          }
        }
        .disabled(session.hasDraft || session.phase != .idle)
      } label: {
        Text(document.usesSample ? "Sample" : "Live")
          .font(.subheadline.weight(.medium))
      }
      .accessibilityIdentifier("demo.input")
    }
  }
#endif
