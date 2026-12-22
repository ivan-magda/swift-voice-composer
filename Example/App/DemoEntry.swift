import Foundation

struct DemoEntry: Identifiable {
  enum Content {
    case text(String)
    case audio(DemoRecording)
  }

  let id = UUID()
  let date = Date()
  let content: Content
}
