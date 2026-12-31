import SwiftUI
import VoiceComposer

#if os(macOS)
  import AppKit
#endif

/// The app owns the text field and the draft. Only the dictated suffix belongs to the session.
struct StandaloneDictation: View {
  @Binding var draft: String

  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase
  @StateObject private var session = DictationSession()
  @State private var original: String?
  @State private var notice: String?

  @State private var speech = DemoSpeech()
  @State private var availability: DictationModel.Availability?
  @State private var confirmsInstallation = false
  @State private var progress: Double?
  @State private var setup: Task<Void, Never>?

  var body: some View {
    NavigationStack {
      Form {
        Section {
          TextField("Type or dictate a note", text: $draft, axis: .vertical)
            .lineLimit(4...10)
            .disabled(original != nil)
            .accessibilityLabel("Draft")
            .accessibilityIdentifier("dictation.draft")
        } footer: {
          Text("Dictation adds words to the end of your draft. Stop to edit them.")
        }

        Section {
          SpeechPickers(speech: $speech, standalone: true)
            .disabled(original != nil || progress != nil)

          controls

          if speech.detectsLanguage, let locale = session.detectedLocale {
            LabeledContent("Detected language", value: name(of: locale))
          }
        } footer: {
          if let notice {
            Text(notice)
          } else {
            Text("This example uses the real microphone. Audio stays on this device.")
          }
        }
      }
      .formStyle(.grouped)
      .navigationTitle("Standalone dictation")
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Done") {
            dismiss()
          }
          .disabled(original != nil)
        }
      }
    }
    #if os(macOS)
      .frame(minWidth: 380, minHeight: 410)
      .background(StopOnMinimize(session: session))
    #endif
    .interactiveDismissDisabled(original != nil)
    .onReceive(session.$state, perform: updateDraft)
    .task(id: speech) {
      setup?.cancel()
      session.cancel()
      await checkModel()
    }
    .onChange(of: scenePhase) { phase in
      if phase == .background {
        session.stop()
      }
    }
    .onDisappear {
      setup?.cancel()
      session.cancel()
    }
  }
}

// MARK: - Dictation

extension StandaloneDictation {
  @ViewBuilder
  private var controls: some View {
    switch session.state {
    case .preparing:
      Button("Cancel start", action: session.cancel)
    case .listening:
      Button(action: session.stop) {
        Label("Stop dictation", systemImage: "stop.fill")
      }
      .tint(.red)
      .accessibilityValue("Listening")
    case .finishing:
      ProgressView("Finishing dictation…")
    case .idle, .finished, .failed:
      modelControls
    }
  }

  private func start(using model: DictationModel) {
    original = draft
    notice = nil
    session.start(using: model)
  }

  private func updateDraft(_ state: DictationSession.State) {
    guard let original else {
      return
    }

    switch state {
    case .idle:
      self.original = nil
    case .preparing:
      break
    case .listening(let text), .finishing(let text):
      draft = appending(text, to: original)
    case .finished(let text, let reason):
      draft = appending(text, to: original)
      self.original = nil

      if reason == .interrupted {
        notice = "Dictation was interrupted. Check the last words."
      } else if reason == .durationLimit {
        notice = "Dictation reached the time limit. Start again to add more."
      } else if text.isEmpty {
        notice = "No speech detected."
      }
    case .failed(let error, let partialText):
      draft = appending(partialText, to: original)
      self.original = nil
      notice = message(for: error)

      if error == .modelNotInstalled || error == .recognitionUnavailable {
        availability = .unavailable
      }
    }
  }

  private func appending(_ text: String, to original: String) -> String {
    guard !text.isEmpty else {
      return original
    }

    let needsSpace = original.last?.isWhitespace == false
    return original + (needsSpace ? " " : "") + text
  }
}

// MARK: - Model setup

extension StandaloneDictation {
  @ViewBuilder
  private var modelControls: some View {
    if let progress {
      ProgressView("Installing speech model…", value: progress)
    } else {
      switch availability {
      case nil:
        ProgressView("Checking speech model…")
      case .installed(let model), .systemManaged(let model):
        if speech.usesTinyASR {
          LabeledContent("Language pack", value: "Installed")
        }

        Button {
          start(using: model)
        } label: {
          if speech.detectsLanguage {
            Label("Dictate", systemImage: "mic.fill")
          } else {
            Label("Dictate in \(name(of: model.locale))", systemImage: "mic.fill")
          }
        }
      case .installationRequired(let installation):
        installButton(installation)
      case .installationPending(let installation):
        Text("Installation pending for \(modelName(installation.locale)).")
        Button("Check again") {
          setup = Task { await checkModel(installation) }
        }
        installButton(installation)
      case .unsupported:
        Text("Choose another language. This one isn’t supported on this device.")
      case .unavailable:
        Text("On-device dictation is unavailable for this language.")
        Button("Check availability again") {
          setup = Task { await checkModel() }
        }
      }
    }
  }

  private func name(of locale: Locale) -> String {
    Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
  }

  private func modelName(_ locale: Locale) -> String {
    speech.usesTinyASR ? "TinyASR" : name(of: locale)
  }

  private func checkModel(_ installation: DictationModel.Installation? = nil) async {
    availability = nil
    notice = nil

    let status: DictationModel.Availability
    if let installation {
      status = await installation.availability()
    } else {
      status = await DictationModel.availability(for: speech.locale, using: speech.recognition)
    }

    if !Task.isCancelled {
      availability = status
    }
  }

  private func installButton(_ installation: DictationModel.Installation) -> some View {
    Button {
      confirmsInstallation = true
    } label: {
      Label("Install \(modelName(installation.locale))", systemImage: "arrow.down.circle")
    }
    .confirmationDialog("Install speech model?", isPresented: $confirmsInstallation) {
      Button("Install") {
        setup = Task { await install(installation) }
      }
    } message: {
      if speech.usesTinyASR {
        let size = speech.detectsLanguage ? 39 : 35
        Text(
          """
          Download missing files for offline dictation in English, Russian and Ukrainian. \
          The full download is about \(size) MB.
          """
        )
      } else {
        Text("The system may download a model for \(name(of: installation.locale)).")
      }
    }
  }

  private func install(_ installation: DictationModel.Installation) async {
    progress = 0
    notice = nil
    defer { progress = nil }

    do {
      let model = try await installation.install { fraction in
        progress = fraction
      }

      try Task.checkCancellation()
      availability = .installed(model)
    } catch {
      guard !Task.isCancelled else {
        return
      }

      await checkModel(installation)
      notice = message(for: error as? DictationError ?? .installationFailed)
    }
  }

  private func message(for error: DictationError) -> String {
    switch error {
    case .microphoneAccessDenied:
      "Allow microphone access in Settings to dictate."
    case .recognitionAccessDenied:
      "Allow speech recognition in Settings to dictate."
    case .microphoneBusy:
      "Stop audio in the other window before dictating."
    case .reservationLimitReached:
      "This app has reached the system limit for speech languages."
    case .installationFailed:
      "The speech model couldn’t be installed. Check your connection and try again."
    case .modelNotInstalled, .recognitionUnavailable:
      "The speech model is unavailable. Check again or choose another language."
    default:
      "Dictation stopped. Check your draft before continuing."
    }
  }
}

// MARK: - Window visibility

#if os(macOS)
  // Minimizing a Mac window can leave its scene inactive, just like a change of focus.
  private struct StopOnMinimize: NSViewRepresentable {
    let session: DictationSession

    func makeNSView(context: Context) -> Observer {
      let view = Observer()
      NotificationCenter.default.addObserver(
        view,
        selector: #selector(Observer.didMinimize(_:)),
        name: NSWindow.didMiniaturizeNotification,
        object: nil
      )
      return view
    }

    func updateNSView(_ view: Observer, context: Context) {
      view.session = session
    }

    final class Observer: NSView {
      weak var session: DictationSession?

      @objc func didMinimize(_ notification: Notification) {
        guard let window, let minimized = notification.object as? NSWindow,
          minimized === window || minimized === window.sheetParent
        else {
          return
        }

        session?.stop()
      }
    }
  }
#endif
