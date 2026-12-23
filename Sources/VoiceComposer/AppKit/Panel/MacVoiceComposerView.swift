#if os(macOS)
  import AppKit

  /// A self-sizing bar for one document in one window.
  /// Install the bar below the document in a descendant of the overlay container.
  @MainActor
  public final class VoiceComposerView: NSView {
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

    /// Shown inside the card before the ordinary text, as wide as its content while the text
    /// stays usable. Use a control without a background, up to 28 points tall.
    /// Size it with constraints or an intrinsic size. After its content changes size, set
    /// `needsLayout` on this view.
    public var leadingView: NSView? {
      didSet { replace(oldValue, with: leadingView) }
    }

    /// Shown inside the card between the ordinary text and the main action, sized like
    /// `leadingView`.
    public var trailingView: NSView? {
      didSet { replace(oldValue, with: trailingView) }
    }

    private weak var container: NSView?
    private let surface = ComposerSurface()
    private var barHeight: CGFloat = 54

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

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
      fatalError("Use init(overlayContainer:configuration:session:)")
    }

    public override var intrinsicContentSize: NSSize {
      NSSize(width: NSView.noIntrinsicMetric, height: barHeight)
    }

    public override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      observeWindow()
      if window != nil && !isHiddenOrHasHiddenAncestor {
        connect()
      } else {
        session.detach(self)
      }
    }

    public override func viewDidHide() {
      super.viewDidHide()
      session.detach(self)
    }

    public override func viewDidUnhide() {
      super.viewDidUnhide()
      if window != nil {
        connect()
      }
    }

    public override func layout() {
      super.layout()
      surface.needsLayout = true
    }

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
