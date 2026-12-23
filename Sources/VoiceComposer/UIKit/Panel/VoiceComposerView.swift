#if canImport(UIKit)
  import UIKit

  /// A self-sizing input bar. Install it below the document, above the keyboard.
  /// The overlay container must be an ancestor with room for the transcript.
  @MainActor
  public final class VoiceComposerView: UIView {
    public weak var delegate: (any VoiceComposerViewDelegate)? {
      didSet { render() }
    }

    public let session: VoiceComposerSession

    public var configuration: VoiceComposerConfiguration {
      didSet {
        if session.observer === self {
          session.send(.configure(configuration))
        }
      }
    }

    /// Shown before the ordinary field, as wide as its content while the field stays usable.
    /// Size it with constraints or an intrinsic size. After its content changes size, call
    /// `setNeedsLayout()` on this view.
    public var leadingView: UIView? {
      didSet { replace(oldValue, with: leadingView) }
    }

    /// Shown between the ordinary field and the main action, sized like `leadingView`.
    public var trailingView: UIView? {
      didSet { replace(oldValue, with: trailingView) }
    }

    private weak var container: UIView?
    private let surface = ComposerSurface()
    private var barHeight: CGFloat = 60
    private var visibilityObservers: [NSKeyValueObservation] = []

    public init(
      overlayContainer: UIView,
      configuration: VoiceComposerConfiguration = .init(),
      session: VoiceComposerSession? = nil
    ) {
      self.container = overlayContainer
      self.configuration = configuration
      self.session = session ?? VoiceComposerSession()
      super.init(frame: .zero)
      surface.owner = self
      setContentHuggingPriority(.required, for: .vertical)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
      fatalError("Use init(overlayContainer:configuration:session:)")
    }

    public override var intrinsicContentSize: CGSize {
      CGSize(width: UIView.noIntrinsicMetric, height: barHeight)
    }

    public override var isHidden: Bool {
      didSet { updateVisibility() }
    }

    public override func didMoveToWindow() {
      super.didMoveToWindow()
      visibilityObservers.removeAll()
      observeScene()
      guard window != nil else {
        session.detach(self)
        surface.removeFromSuperview()
        return
      }

      observeAncestors()
      updateVisibility(takeOwnership: true)
    }

    public override func didMoveToSuperview() {
      super.didMoveToSuperview()
      if window != nil {
        observeAncestors()
        updateVisibility()
      }
    }

    public override func layoutSubviews() {
      super.layoutSubviews()
      surface.setNeedsLayout()
    }

    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      // The transparent sizing view has no controls of its own.
      false
    }

    func relinquishPanel() {
      commitInput()
      surface.presented = false
      surface.drop.stop()
      surface.submission.cancel()
      surface.track.cancelParticles()
      surface.waves.stop()
      surface.field.cancelReveal()
      surface.endEditing(true)
      surface.isHidden = true
    }

    func render() {
      guard session.observer === self else {
        return
      }

      // Moving a whole subtree inside the same window doesn't notify its descendants.
      let mediaActive = session.phase == .recording || session.state.playback != .stopped
      if mediaActive && hiddenByParent {
        observeAncestors()
        session.detach(self)
        return
      }

      surface.display(session.state)
      if let voice = session.state.voice, voice.awaitingPresentation {
        let id = voice.attempt
        surface.field.whenTranscriptVisible { [weak self] in
          guard let self, session.observer === self else {
            return
          }

          session.send(.transcriptVisible(attempt: id))
        }
      }
    }

    func resize(to height: CGFloat) {
      guard barHeight != height else {
        return
      }

      barHeight = height
      invalidateIntrinsicContentSize()
    }
  }

  // MARK: - Visibility

  extension VoiceComposerView {
    private var ancestors: some Sequence<UIView> {
      sequence(first: self as UIView, next: \.superview).dropFirst()
    }

    private var hiddenByParent: Bool {
      // A window can still be hidden during its initial layout.
      ancestors.contains { $0 !== window && $0.isHidden }
    }

    private func observeScene() {
      let center = NotificationCenter.default
      let name = UIScene.didEnterBackgroundNotification
      center.removeObserver(self, name: name, object: nil)
      if let scene = window?.windowScene {
        center.addObserver(self, selector: #selector(windowWasHidden), name: name, object: scene)
      }
    }

    @objc private func windowWasHidden() {
      // The app stays in the foreground while another of its windows is open.
      if session.observer === self {
        session.interruptCapture()
      }
    }

    private func observeAncestors() {
      // UIKit does not forward ancestor visibility changes to descendants.
      visibilityObservers = ancestors.map { ancestor in
        ancestor.layer.observe(\.isHidden) { [weak self, weak ancestor] _, _ in
          MainActor.assumeIsolated {
            self?.ancestorVisibilityChanged(ancestor)
          }
        }
      }
    }

    private func ancestorVisibilityChanged(_ view: UIView?) {
      guard let view else {
        return
      }

      if !isDescendant(of: view) {
        observeAncestors()
      } else if view.isHidden {
        session.detach(self)
        return
      }

      updateVisibility()
    }

    private func updateVisibility(takeOwnership: Bool = false) {
      guard window != nil, !isHidden, !hiddenByParent else {
        session.detach(self)
        return
      }

      if takeOwnership || session.observer == nil {
        connect()
      }
    }
  }

  // MARK: - Document overlay

  extension VoiceComposerView {
    /// Characters still being composed are already on screen, so a leaving panel keeps them.
    /// Beside a recording they would count as the edit that retires it.
    private func commitInput() {
      let state = session.state
      if state.editor.isComposing && state.voice == nil && state.externalText == nil {
        surface.field.unmarkText()
      }
    }

    private func replace(_ previous: UIView?, with view: UIView?) {
      guard view !== previous else {
        return
      }

      previous?.removeFromSuperview()
      if let view {
        surface.addSubview(view)
      }

      surface.setNeedsLayout()
    }

    private func connect() {
      guard let container, isDescendant(of: container) else {
        return
      }

      if surface.superview == nil {
        container.addSubview(surface)
        surface.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
          surface.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
          surface.leadingAnchor.constraint(equalTo: leadingAnchor),
          surface.trailingAnchor.constraint(equalTo: trailingAnchor),
          surface.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
      }

      surface.isHidden = false
      session.attach(self, configuration: configuration)
    }
  }
#endif
