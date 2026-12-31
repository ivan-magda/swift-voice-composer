import Foundation
import VoiceComposerDictation

#if canImport(VoiceComposer) || canImport(VoiceComposerProofreading)
  #error("Standalone dictation must build without the panel or proofreader.")
#endif

@main
struct DictationApp {
  @MainActor
  static func main() async {
    let session = DictationSession()
    let availability = await DictationModel.availability(for: .current)
    if case .installed(let model) = availability {
      print(model.locale.identifier, session.state)
    }
  }
}
