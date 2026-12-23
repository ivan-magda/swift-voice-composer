#if DEBUG && os(iOS)
  import Combine
  import SwiftUI
  import UIKit
  import VoiceComposer

  /// Internal integration experiment. Keep a foreign editor alive behind a temporary composer.
  struct AlternatePanel: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> AlternatePanelController {
      AlternatePanelController()
    }

    func updateUIViewController(_ controller: AlternatePanelController, context: Context) {}
  }

  @MainActor
  final class AlternatePanelController: UIViewController, VoiceComposerViewDelegate {
    private let field = UITextField()
    private let original = UIStackView()
    private let receipt = UILabel()
    private let session = makeDemoSession()
    private var composer: VoiceComposerView?
    private var selection: UITextRange?
    private var focused = false
    private var changes: AnyCancellable?

    override func viewDidLoad() {
      super.viewDidLoad()
      view.backgroundColor = .systemBackground

      let record = UIButton(type: .system)
      record.configuration = .filled()
      record.setImage(UIImage(systemName: "waveform"), for: .normal)
      record.accessibilityIdentifier = "alternate.start"
      record.accessibilityLabel = "Record a separate message"
      record.addTarget(self, action: #selector(start), for: .primaryActionTriggered)

      field.borderStyle = .roundedRect
      field.text = "Coffee at seven"
      field.accessibilityIdentifier = "alternate.field"

      original.spacing = 10
      original.addArrangedSubview(field)
      original.addArrangedSubview(record)
      original.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(original)

      receipt.text = "Separate voice message"
      receipt.numberOfLines = 0
      receipt.textAlignment = .center
      receipt.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(receipt)

      let area = view.safeAreaLayoutGuide
      NSLayoutConstraint.activate([
        record.widthAnchor.constraint(equalToConstant: 52),
        original.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 16),
        original.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -16),
        original.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -8),
        original.heightAnchor.constraint(equalToConstant: 46),
        receipt.topAnchor.constraint(equalTo: area.topAnchor, constant: 24),
        receipt.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: 16),
        receipt.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -16),
      ])

      changes = session.$phase.removeDuplicates().dropFirst().sink { [weak self] phase in
        if phase == .idle {
          Task { @MainActor in self?.restore() }
        }
      }
    }

    override func viewDidAppear(_ animated: Bool) {
      super.viewDidAppear(animated)
      field.becomeFirstResponder()
      let end = field.endOfDocument
      if let start = field.position(from: end, offset: -5) {
        field.selectedTextRange = field.textRange(from: start, to: end)
      }
    }

    func voiceComposerView(
      _ view: VoiceComposerView,
      submit output: VoiceComposerOutput
    ) async throws {
      switch output {
      case .audio(let recording):
        let file = try await DemoRecording.copy(recording)
        receipt.text = "Voice message · " + file.duration.formatted()
      case .text(let text):
        receipt.text = text
      }
    }
  }

  // MARK: - Temporary replacement

  extension AlternatePanelController {
    @objc private func start() {
      focused = field.isFirstResponder
      selection = field.selectedTextRange
      field.resignFirstResponder()
      original.isHidden = true

      let composer = VoiceComposerView(overlayContainer: view, session: session)
      self.composer = composer
      composer.delegate = self
      composer.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(composer)
      NSLayoutConstraint.activate([
        composer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
        composer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        composer.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
      ])

      startDemoRecording(session)
    }

    private func restore() {
      guard session.phase == .idle else {
        return
      }

      composer?.removeFromSuperview()
      composer = nil
      original.isHidden = false
      if focused {
        field.becomeFirstResponder()
      }

      field.selectedTextRange = selection
    }
  }
#endif
