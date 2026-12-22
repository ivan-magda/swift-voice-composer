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

    public var leadingView: UIView? {
      didSet { replace(oldValue, with: leadingView) }
    }

    public var trailingView: UIView? {
      didSet { replace(oldValue, with: trailingView) }
    }

    private weak var container: UIView?
    private let surface = ComposerSurface()
    private var barHeight: CGFloat = 60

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
      didSet {
        surface.isHidden = isHidden
        if isHidden {
          session.detach(self)
        } else if window != nil {
          connect()
        }
      }
    }

    public override func didMoveToWindow() {
      super.didMoveToWindow()
      if window == nil {
        session.detach(self)
        surface.removeFromSuperview()
      } else if !isHidden {
        connect()
      }
    }

    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
      // The transparent sizing view has no controls of its own.
      false
    }

    func relinquishPanel() {
      surface.endEditing(true)
      surface.isHidden = true
    }

    func render() {
      guard session.observer === self else {
        return
      }

      surface.display(session.state)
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
