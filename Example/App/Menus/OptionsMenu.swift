import SwiftUI
import VoiceComposer

struct OptionsMenu: View {
  @ObservedObject var document: DemoDocument
  @ObservedObject var session: VoiceComposerSession
  let showDictation: () -> Void

  private var canConfigure: Bool {
    !session.hasDraft && session.phase == .idle
  }

  private var live: Bool {
    #if DEBUG
      !document.usesSample
    #else
      true
    #endif
  }

  var body: some View {
    Menu {
      Section {
        Button(action: showDictation) {
          Label("Standalone dictation", systemImage: "mic.and.signal.meter")
        }
        .disabled(session.phase != .idle && session.phase != .editing)
      }

      if !canConfigure {
        Text("Finish this draft to change composers.")
      }

      Group {
        Picker("Integration", selection: $document.native) {
          Text("SwiftUI").tag(false)
          #if os(macOS)
            Text("AppKit").tag(true)
          #else
            Text("UIKit").tag(true)
          #endif
        }

        Picker("Controls", selection: $document.controls) {
          ForEach(DemoDocument.Controls.allCases, id: \.self) { style in
            Text(style.rawValue).tag(style)
          }
        }
      }
      .pickerStyle(.inline)
      .disabled(!canConfigure)

      Picker("Theme", selection: $document.theme) {
        ForEach(DemoDocument.Theme.allCases, id: \.self) { theme in
          Text(theme.rawValue).tag(theme)
        }
      }
      .pickerStyle(.menu)

      Toggle("Button titles", isOn: $document.showsTitles)

      if live {
        Menu("Speech language") {
          Picker("Speech language", selection: $document.locale) {
            Text("System default").tag(nil as Locale?)
            Text("English (US)").tag(Locale(identifier: "en-US") as Locale?)
            Text("Russian (Russia)").tag(Locale(identifier: "ru-RU") as Locale?)
          }
          .pickerStyle(.inline)
        }
        .disabled(!canConfigure || document.controls == .audioOnly)
      }

      #if DEBUG
        Section {
          Toggle("Reject next submission", isOn: $document.rejectNext)
            .disabled(session.phase == .submitting)
        }
      #endif
    } label: {
      Label("Composer options", systemImage: "slider.horizontal.3")
        .labelStyle(.iconOnly)
    }
    .accessibilityIdentifier("demo.options")
  }
}
