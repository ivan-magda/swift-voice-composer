#if os(macOS)
  import AppKit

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
  public final class VoiceComposerView: NSView {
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

    /// A control inside the card, before the text. Defaults to `nil`.
    ///
    /// Use a control without a background, up to 28 points tall. It is as wide as its content, as
    /// long as the text keeps enough space. Size it with constraints or an intrinsic size, and set
    /// `needsLayout` on the composer when that size changes.
    ///
    /// The composer hides it while a spoken draft is open and in ``SubmissionMode/audioOnly``. It
    /// also sets `isHidden` itself, so to remove the control, set this property to `nil`.
    public var leadingView: NSView? {
      didSet { replace(oldValue, with: leadingView) }
    }

    /// A control inside the card, between the text and the main button. Defaults to `nil`.
    ///
    /// It is sized and hidden like the leading view.
    public var trailingView: NSView? {
      didSet { replace(oldValue, with: trailingView) }
    }

    private weak var container: NSView?
    private let surface = ComposerSurface()
    private var barHeight: CGFloat = 54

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
      overlayContainer: NSView,
      configuration: VoiceComposerConfiguration = .init(),
      session: VoiceComposerSession? = nil
    ) {
      container = overlayContainer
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
    public override var intrinsicContentSize: NSSize {
      NSSize(width: NSView.noIntrinsicMetric, height: barHeight)
    }

    /// Shows the panel in a new window, or stops recording and playback when the view leaves one.
    public override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      observeWindow()
      if window != nil && !isHiddenOrHasHiddenAncestor {
        connect()
      } else {
        session.detach(self)
      }
    }

    /// Removes the panel and stops recording and playback. The draft stays.
    public override func viewDidHide() {
      super.viewDidHide()
      session.detach(self)
    }

    /// Shows the panel with its draft again. Recording doesn't resume.
    public override func viewDidUnhide() {
      super.viewDidUnhide()
      if window != nil {
        connect()
      }
    }

    /// Lays out the floating panel together with the bar.
    public override func layout() {
      super.layout()
      surface.needsLayout = true
    }

    /// Always returns `nil`.
    ///
    /// The bar only reserves space. The panel in the overlay container receives the clicks.
    public override func hitTest(_ point: NSPoint) -> NSView? {
      // This view reserves space. Interactive content belongs to the overlay.
      nil
    }

    func render() {
      guard session.observer === self else {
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

    func relinquishPanel() {
      commitInput()
      surface.presented = false
      surface.returnsFocus = false
      surface.field.cancelReveal()
      if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: surface) {
        window?.makeFirstResponder(nil)
      }

      surface.removeFromSuperview()
    }

    func resize(to height: CGFloat) {
      guard barHeight != height else {
        return
      }

      barHeight = height
      invalidateIntrinsicContentSize()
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

    private func observeWindow() {
      let center = NotificationCenter.default
      let handlers = [
        NSWindow.willCloseNotification: #selector(windowWillClose),
        NSWindow.didChangeOcclusionStateNotification: #selector(windowVisibilityChanged),
      ]

      for (name, handler) in handlers {
        center.removeObserver(self, name: name, object: nil)
        if let window {
          center.addObserver(self, selector: handler, name: name, object: window)
        }
      }
    }

    @objc private func windowWillClose() {
      if session.observer === self {
        commitInput()
      }

      // A retained NSWindow keeps its view hierarchy and can be shown again.
      act(.detach)
    }

    @objc private func windowVisibilityChanged() {
      // A covered window stays visible. A minimized or ordered-out one has no panel to stop from.
      if window?.isVisible == false {
        act(.capture(.pause))
      }
    }

    private func connect() {
      guard let container, isDescendant(of: container) else {
        return
      }

      if surface.superview == nil {
        surface.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(surface)
        NSLayoutConstraint.activate([
          surface.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
          surface.leadingAnchor.constraint(equalTo: leadingAnchor),
          surface.trailingAnchor.constraint(equalTo: trailingAnchor),
          surface.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
      }

      session.attach(self, configuration: configuration)
    }

    private func replace(_ oldView: NSView?, with view: NSView?) {
      guard oldView !== view else {
        return
      }

      oldView?.removeFromSuperview()
      if let view {
        surface.addSubview(view)
      }

      surface.needsLayout = true
    }
  }
#endif
