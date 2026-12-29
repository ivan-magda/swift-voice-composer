import SwiftUI
import VoiceComposer

struct DemoWindow: View {
  @Environment(\.scenePhase) private var scenePhase
  @StateObject private var chat = DemoDocument(kind: .chat)
  @StateObject private var notes = DemoDocument(kind: .notes)
  @State private var showsDictation = false
  @State private var dictationDraft = ""
  @State private var selection: DemoDocument.Kind =
    CommandLine.arguments.contains("-notes") ? .notes : .chat

  #if DEBUG
    @State private var startSample = CommandLine.arguments.contains("-record")
  #endif

  private var document: DemoDocument {
    selection == .chat ? chat : notes
  }

  var body: some View {
    NavigationStack {
      documentView
        .id(ObjectIdentifier(document.session))
        .navigationTitle("Voice Composer")
        #if os(iOS)
          .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
          #if DEBUG
            ToolbarItem(placement: .navigation) {
              InputMenu(document: document, session: document.session)
            }
          #endif

          ToolbarItem(placement: .principal) {
            Picker("Document", selection: $selection) {
              Text("Chat").tag(DemoDocument.Kind.chat)
              Text("Notes").tag(DemoDocument.Kind.notes)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .accessibilityIdentifier("demo.document")
          }

          ToolbarItem(placement: .primaryAction) {
            OptionsMenu(document: document, session: document.session) {
              showsDictation = true
            }
          }
        }
        #if DEBUG
          .task {
            guard startSample else {
              return
            }

            startSample = false

            await Task.yield()
            guard !Task.isCancelled, document.usesSample else {
              return
            }

            startDemoRecording(document.session)
          }
        #endif
    }
    .sheet(isPresented: $showsDictation) {
      // On iOS 16 the sheet can keep the phase it had when presented.
      StandaloneDictation(draft: $dictationDraft)
        .environment(\.scenePhase, scenePhase)
    }
  }

  @ViewBuilder
  private var documentView: some View {
    if document.native {
      NativeDocument(document: document)
    } else {
      Timeline(document: document, session: document.session)
        .voiceComposer(
          text: document.kind == .notes ? $notes.draft : nil,
          configuration: document.configuration,
          session: document.session,
          leading: {
            if document.kind == .notes, document.controls != .audioOnly {
              Button(action: document.insertDate) {
                Label("Insert date", systemImage: "calendar.badge.plus")
                  .labelStyle(.iconOnly)
                  #if os(iOS)
                    .frame(minWidth: 44, minHeight: 44)
                  #else
                    .frame(minWidth: 28, minHeight: 28)
                  #endif
                  .contentShape(.rect)
              }
              .buttonStyle(.plain)
              .disabled(!document.draft.isEmpty)
              .help("Start a note with today’s date")
              .accessibilityIdentifier("demo.insertDate")
            }
          },
          onSubmit: document.accept
        )
    }
  }
}
