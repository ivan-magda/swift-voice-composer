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
        SpeechPickers(speech: $document.speech, standalone: false)
          .pickerStyle(.menu)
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

// MARK: - Speech

struct SpeechPickers: View {
  @Binding var speech: DemoSpeech
  let standalone: Bool

  var body: some View {
    #if canImport(VoiceComposerTinyASR)
      Picker("Recognition", selection: $speech.usesTinyASR) {
        Text("Apple Speech").tag(false)
        if standalone {
          Text("TinyASR").tag(true)
        } else {
          Text("TinyASR (download up to 40 MB)")
            .accessibilityIdentifier("TinyASR")
            .tag(true)
        }
      }
    #endif

    if speech.usesTinyASR {
      Picker("Speech language", selection: $speech.tinyLanguage) {
        Text("Auto-detect").tag(nil as Locale?)
        Text("English").tag(Locale(identifier: "en-US") as Locale?)
        Text("Russian").tag(Locale(identifier: "ru-RU") as Locale?)
        Text("Ukrainian").tag(Locale(identifier: "uk-UA") as Locale?)
      }
    } else {
      Picker("Speech language", selection: $speech.appleLanguage) {
        Text("System default").tag(nil as Locale?)
        Text("English (US)").tag(Locale(identifier: "en-US") as Locale?)
        if standalone {
          Text("German (Germany)").tag(Locale(identifier: "de-DE") as Locale?)
        }
        Text("Russian (Russia)").tag(Locale(identifier: "ru-RU") as Locale?)
      }
    }
  }
}
