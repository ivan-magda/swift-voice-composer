import Foundation

#if os(macOS)
  @main
  enum Command {
    static func main() async throws {
      guard CommandLine.arguments.count == 2, let mode = Mode(rawValue: CommandLine.arguments[1])
      else {
        print("Usage: TinyReplayMac apple|tiny|auto|file")
        return
      }

      let assets = URL(filePath: FileManager.default.currentDirectoryPath).appending(path: "Assets")
      print(try await Pilot.run(mode: mode, assets: assets))
    }
  }
#else
  import SwiftUI

  @main
  struct ReplayApp: App {
    var body: some Scene {
      WindowGroup {
        ReplayView()
      }
    }
  }

  struct ReplayView: View {
    @State private var selected: Mode = .tiny
    @State private var running: Mode?
    @State private var report = ""

    var body: some View {
      NavigationStack {
        Form {
          Picker("Recognizer", selection: $selected) {
            Text("Apple").tag(Mode.apple)
            Text("TinyASR").tag(Mode.tiny)
            Text("TinyASR + TinyLID").tag(Mode.auto)
            Text("TinyASR file pass").tag(Mode.file)
          }
          .disabled(running != nil)

          if running != nil {
            ProgressView("Replaying clips…")
            Button("Cancel", role: .cancel) {
              running = nil
            }
          } else {
            Button("Run") {
              report = ""
              running = selected
            }
          }

          if !report.isEmpty {
            ShareLink("Share results", item: report)
            Text(report)
              .font(.caption.monospaced())
              .textSelection(.enabled)
          }
        }
        .navigationTitle("TinyASR replay")
        .task(id: running) {
          guard let running else {
            return
          }

          let assets = Bundle.main.bundleURL.appending(path: "Assets")
          do {
            let result = try await Pilot.run(mode: running, assets: assets)
            try Task.checkCancellation()
            report = result
          } catch {
            guard !Task.isCancelled else {
              return
            }

            report = String(describing: error)
          }

          self.running = nil
        }
      }
    }
  }
#endif
