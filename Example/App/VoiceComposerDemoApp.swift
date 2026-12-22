import SwiftUI

@main
struct VoiceComposerDemoApp: App {
  var body: some Scene {
    WindowGroup {
      #if DEBUG && os(iOS)
        if CommandLine.arguments.contains("-alternate") {
          AlternatePanel()
        } else {
          DemoWindow()
        }
      #else
        DemoWindow()
          #if os(macOS)
            .frame(minWidth: 350, minHeight: 380)
          #endif
      #endif
    }
    #if os(macOS)
      .defaultSize(width: 560, height: 750)
      .windowToolbarStyle(.unifiedCompact(showsTitle: false))
    #endif
  }
}
