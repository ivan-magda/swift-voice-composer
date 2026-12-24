#if canImport(UIKit)
  import UIKit

  /// A bar for text and voice input that sizes itself.
  ///
  /// Place it at the bottom of a document. On iOS, keep it above the keyboard. The bar reserves
  /// space in your layout, and the transcript floats above it in a container that you choose.
  ///
  /// ```swift
  /// let composer = VoiceComposerView(overlayContainer: view)
  /// composer.delegate = self
  /// bottomStack.addArrangedSubview(composer)
  /// ```
  ///
  /// The view follows a few rules:
  /// - Recording and playback stop when the view or one of its ancestors is hidden, and when the
  ///   view leaves its window. The draft stays in ``session``.
  /// - On iOS, recording and playback also stop when the app moves to the background. On the Mac,
  ///   minimizing the window stops only recording.
  /// - Recording never resumes on its own.
  ///
  /// Use the view on the main thread.
  @MainActor
  public final class VoiceComposerView: UIView {
    /// The object that accepts results.
    ///
    /// The view doesn't retain it. Without a delegate, the submit buttons are disabled.
    public weak var delegate: (any VoiceComposerViewDelegate)? {
      didSet { render() }
    }

    /// The draft that this view shows.
    ///
    /// It is the session you passed to the initializer, or a new one.
    public let session: VoiceComposerSession

    /// The options of the panel.
    ///
    /// You can change them while a draft is open. ``VoiceComposerConfiguration`` describes when
    /// each option takes effect.
    public var configuration: VoiceComposerConfiguration {
      didSet {
        if session.observer === self {
          session.send(.configure(configuration))
        }
      }
    }

    /// A control before the text field. Defaults to `nil`.
    ///
    /// It is as wide as its content, as long as the field keeps enough space. Size it with
    /// constraints or an intrinsic size, and call `setNeedsLayout()` on the composer when that size
    /// changes.
    ///
    /// The composer hides it while a recording is open and in ``SubmissionMode/audioOnly``. It also
    /// sets `isHidden` itself, so to remove the control, set this property to `nil`.
    public var leadingView: UIView? {
      didSet { replace(oldValue, with: leadingView) }
    }

    /// A control between the text field and the main button. Defaults to `nil`.
    ///
    /// It is sized and hidden like the leading view.
    public var trailingView: UIView? {
      didSet { replace(oldValue, with: trailingView) }
    }

    private weak var container: UIView?
    private let surface = ComposerSurface()
    private var barHeight: CGFloat = 60
    private var visibilityObservers: [NSKeyValueObservation] = []

    /// Creates a composer view.
    ///
    /// Add the view to the container or one of its descendants. The panel appears only if the
    /// container is an ancestor when the view enters a window.
    ///
    /// - Parameters:
    ///   - overlayContainer: The view that holds the floating transcript. Choose an ancestor that
    ///     covers the space above the bar. The composer doesn't retain it.
    ///   - configuration: The options of the panel. Defaults to the options of
    ///     ``VoiceComposerConfiguration/init()``.
    ///   - session: The draft to show. Defaults to `nil`, which creates a new one.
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

    /// Not available. Use `init(overlayContainer:configuration:session:)`.
    @available(*, unavailable)
    public required init?(coder: NSCoder) {
      fatalError("Use init(overlayContainer:configuration:session:)")
    }

    /// The height of the bar. It grows with the text in the editor and has no width of its own.
    public override var intrinsicContentSize: CGSize {
      CGSize(width: UIView.noIntrinsicMetric, height: barHeight)
    }

    /// Whether the bar and its floating panel are hidden.
    ///
    /// Hiding the view stops recording and playback and keeps the draft.
    public override var isHidden: Bool {
      didSet { updateVisibility() }
    }

    /// Shows the panel in a new window, or stops recording and playback when the view leaves one.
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

    /// Updates the panel for the visibility of the new ancestors.
    public override func didMoveToSuperview() {
      super.didMoveToSuperview()
      if window != nil {
        observeAncestors()
        updateVisibility()
      }
    }

    /// Lays out the floating panel together with the bar.
    public override func layoutSubviews() {
      super.layoutSubviews()
      surface.setNeedsLayout()
    }

    /// Always returns `false`.
    ///
    /// The bar only reserves space. The panel in the overlay container receives the touches.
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
