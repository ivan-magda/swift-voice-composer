import SwiftUI
import VoiceComposer

#if os(macOS)
  import AppKit
  typealias NativeView = NSView
  typealias NativeRepresentable = NSViewRepresentable
#else
  import UIKit
  typealias NativeView = UIView
  typealias NativeRepresentable = UIViewRepresentable
#endif

struct NativePanel: NativeRepresentable {
  let session: VoiceComposerSession
  let inbox: Inbox

  #if os(macOS)
    func makeNSView(context: Context) -> NSView {
      makeContainer()
    }

    func updateNSView(_ view: NSView, context: Context) {}
  #else
    func makeUIView(context: Context) -> UIView {
      makeContainer()
    }

    func updateUIView(_ view: UIView, context: Context) {}
  #endif
}

// MARK: - Direct native integration

extension NativePanel {
  private func makeContainer() -> NativeView {
    let container = NativeView()
    var configuration = VoiceComposerConfiguration()
    configuration.submissionMode = .textAndAudio(primary: .audio)

    let panel = VoiceComposerView(
      overlayContainer: container,
      configuration: configuration,
      session: session
    )
    panel.delegate = inbox
    panel.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(panel)

    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      panel.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    return container
  }
}
