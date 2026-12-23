import SwiftUI
import VoiceComposer

#if os(macOS)
  import AppKit

  struct NativeDocument: NSViewControllerRepresentable {
    @ObservedObject var document: DemoDocument

    func makeNSViewController(context: Context) -> DocumentController {
      DocumentController(document: document)
    }

    func updateNSViewController(_ controller: DocumentController, context: Context) {
      controller.composer?.configuration = document.configuration
    }
  }

  typealias PlatformController = NSViewController
#else
  import UIKit

  struct NativeDocument: UIViewControllerRepresentable {
    @ObservedObject var document: DemoDocument

    func makeUIViewController(context: Context) -> DocumentController {
      DocumentController(document: document)
    }

    func updateUIViewController(_ controller: DocumentController, context: Context) {
      controller.composer?.configuration = document.configuration
    }
  }

  typealias PlatformController = UIViewController
#endif

/// The delegate belongs to one document, even when the user switches tabs during export.
final class DocumentController: PlatformController {
  private let document: DemoDocument
  private(set) var composer: VoiceComposerView?

  init(document: DemoDocument) {
    self.document = document
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("Create DocumentController with a document.")
  }

  #if os(macOS)
    override func loadView() {
      view = NSView()
    }
  #endif

  override func viewDidLoad() {
    super.viewDidLoad()

    let timeline = Timeline(document: document, session: document.session)
    #if os(macOS)
      let content = NSHostingView(rootView: timeline)
    #else
      let host = UIHostingController(rootView: timeline)
      addChild(host)
      let content: UIView = host.view
      if #available(iOS 16.4, *) {
        // The timeline ends at the panel, which already stands above the keyboard.
        host.safeAreaRegions = .container
      }
    #endif

    content.setContentHuggingPriority(.init(249), for: .vertical)
    content.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    content.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(content)

    #if os(iOS)
      host.didMove(toParent: self)
    #endif

    let composer = VoiceComposerView(
      overlayContainer: view,
      configuration: document.configuration,
      session: document.session
    )
    self.composer = composer
    composer.delegate = self
    composer.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(composer)

    let area = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      content.topAnchor.constraint(equalTo: area.topAnchor),
      content.leadingAnchor.constraint(equalTo: area.leadingAnchor),
      content.trailingAnchor.constraint(equalTo: area.trailingAnchor),
      content.bottomAnchor.constraint(equalTo: composer.topAnchor),
      composer.leadingAnchor.constraint(equalTo: area.leadingAnchor),
      composer.trailingAnchor.constraint(equalTo: area.trailingAnchor),
    ])

    #if os(macOS)
      composer.bottomAnchor.constraint(equalTo: area.bottomAnchor).isActive = true
    #else
      // The keyboard guide may not activate a tracking constraint until first focus.
      let restingPosition = composer.bottomAnchor.constraint(equalTo: area.bottomAnchor)
      restingPosition.priority = .init(999)
      restingPosition.isActive = true

      let keyboard = view.keyboardLayoutGuide
      keyboard.followsUndockedKeyboard = true
      keyboard.setConstraints(
        [composer.bottomAnchor.constraint(equalTo: keyboard.topAnchor)],
        activeWhenAwayFrom: .top
      )
    #endif
  }
}

// MARK: - Submission

extension DocumentController: VoiceComposerViewDelegate {
  func voiceComposerView(
    _ view: VoiceComposerView,
    submit output: VoiceComposerOutput
  ) async throws {
    try await document.accept(output)
  }
}
