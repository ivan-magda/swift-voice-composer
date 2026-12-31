import SwiftUI
import VoiceComposer

@main
struct ConsumerApp: App {
  var body: some Scene {
    WindowGroup {
      ContentView()
    }
  }
}

// Hosts that already import VoiceComposer can still call the dictation API through it.
extension ConsumerApp {
  func startDictation(using session: VoiceComposer.DictationSession) async {
    let availability = await DictationModel.availability()
    if case .installed(let model) = availability {
      session.start(using: model)
    }
  }
}
