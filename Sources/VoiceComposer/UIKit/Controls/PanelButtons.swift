#if canImport(UIKit)
  import UIKit

  enum PanelRole: String, CaseIterable {
    case capture
    case remove
    case play
    case submitText
    case submitAudio
    case restore
    case enhance
    case undoEnhancement
    case review
  }

  @MainActor
  final class PanelButtons {
    private struct Appearance: Equatable {
      let textSize: UIContentSizeCategory
      let isOpaque: Bool
    }

    let capture = CaptureButton(type: .system)
    let remove = PanelButton(type: .system)
    let play = PanelButton(type: .system)
    let submitText = PanelButton(type: .system)
    let submitAudio = PanelButton(type: .system)
    let restore = PanelButton(type: .system)
    let undoEnhancement = PanelButton(type: .system)
    let enhance = PanelButton(type: .system)
    let review = PanelButton(type: .system)
    private var appearance: Appearance?
    /// Whether the panel has room for short titles beside the words.
    var showsTitles = false

    func install(in surface: UIView, action: @escaping (PanelRole) -> Void) {
      enhance.isHidden = true
      for role in PanelRole.allCases {
        let button = control(for: role)
        button.frame = CGRect(
          x: 0,
          y: 0,
          width: PanelMetrics.action,
          height: PanelMetrics.control
        )

        button.contentHorizontalAlignment = .center
        button.contentVerticalAlignment = .center
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.8

        button.accessibilityIdentifier = "voiceComposer." + role.rawValue
        button.addAction(UIAction { _ in action(role) }, for: .primaryActionTriggered)
        surface.addSubview(button)
      }
    }

    func update(
      _ state: ComposerState,
      textSize: UIContentSizeCategory,
      canReceive: Bool,
      enhancement: EnhancementOffer,
      pending: PanelButton?
    ) {
      updateAppearance(textSize)
      updateCapture(state)
      updatePlayer(state)
      updateSubmission(state, canReceive: canReceive, pending: pending)
      updateEditing(state, enhancement: enhancement)
    }
  }

  // MARK: - Roles

  extension PanelButtons {
    private func control(for role: PanelRole) -> PanelButton {
      switch role {
      case .capture: capture
      case .remove: remove
      case .play: play
      case .submitText: submitText
      case .submitAudio: submitAudio
      case .restore: restore
      case .enhance: enhance
      case .undoEnhancement: undoEnhancement
      case .review: review
      }
    }

    /// Fonts and glass are fixed when a button takes its look, so a new setting applies it again.
    private func updateAppearance(_ textSize: UIContentSizeCategory) {
      let current = Appearance(
        textSize: textSize,
        isOpaque: UIAccessibility.isReduceTransparencyEnabled
      )
      guard current != appearance else {
        return
      }

      appearance = current
      for role in PanelRole.allCases {
        control(for: role).look = nil
      }
    }

    private func updateCapture(_ state: ComposerState) {
      capture.isHidden = state.stage == .editing

      let offer = state.captureOffer
      let symbol: String

      switch offer {
      case .cancel:
        symbol = "xmark"
      case .pause, .resume:
        symbol = ""
      default:
        symbol = "mic.fill"
      }

      capture.isEnabled = state.canCapture

      capture.apply(
        symbol,
        label: offer.title,
        style: captureStyle(for: offer)
      )
      capture.updateGlyph(state)
    }

    private func captureStyle(for offer: ComposerLabel) -> PanelButton.Style {
      switch offer {
      case .pause: .recording
      case .resume: .quiet
      default: .prominent
      }
    }

    private func updatePlayer(_ state: ComposerState) {
      remove.isHidden = !state.showsTrack
      remove.isEnabled = state.submission == nil && !(state.stage == .preparing && state.isDelayed)
      remove.apply("trash", label: ComposerLabel.delete.title)

      play.isHidden = !state.showsPlaySymbol
      play.isEnabled = state.offersPlayback

      let label: ComposerLabel = state.isPlaying ? .stop : .play
      play.apply(state.isPlaying ? "pause.fill" : "play.fill", label: label.title, style: .player)
    }

    private func updateSubmission(
      _ state: ComposerState,
      canReceive: Bool,
      pending: PanelButton?
    ) {
      let choices = [(submitText, MessageFormat.text), (submitAudio, .audio)]
      for (button, format) in choices {
        let control = state.submitControl(for: format)
        button.isPending = pending === button
        button.isHidden = control == nil || !(state.showsPlayer || state.stage == .editing)

        guard let control else {
          continue
        }

        button.isEnabled = button.isPending || (canReceive && control.isEnabled)
        button.apply(
          control.symbol,
          label: control.label,
          title: showsTitles ? control.title : nil,
          style: control.isPrimary ? .prominent : .bare
        )
      }
    }

    private func updateEditing(_ state: ComposerState, enhancement: EnhancementOffer) {
      restore.isHidden = !state.canReturn
      restore.apply("waveform", label: ComposerLabel.restore.title)

      undoEnhancement.isHidden = !state.canUndoEnhancement
      undoEnhancement.apply("arrow.uturn.backward", label: ComposerLabel.undoEnhancement.title)

      let improving = state.phase == .enhancing
      let label: ComposerLabel = improving ? .cancelEnhancement : .enhance
      let title: ComposerLabel = improving ? .enhancing : .enhance

      // Keep the button in place between keystrokes without accepting a stale request.
      if enhancement != .checking {
        enhance.isHidden = !improving && enhancement != .available
      }

      enhance.isPending = enhancement == .checking
      enhance.apply(
        improving ? "xmark" : "sparkles",
        label: label.title,
        title: title.title
      )

      review.isHidden = !state.canEdit || state.voice?.recognition != .incomplete
      review.apply("pencil", label: ComposerLabel.check.title, title: ComposerLabel.check.title)
    }
  }

  // MARK: - Appearance

  extension PanelButtons {
    fileprivate static var titleFont: UIFont {
      let size = UIFont.preferredFont(forTextStyle: .footnote).pointSize
      return .systemFont(ofSize: min(20, size), weight: .medium)
    }

    /// Room for the longest of several titles beside a symbol, so buttons in a column match.
    static func width(of titles: [String]) -> CGFloat {
      let font = titleFont
      let title = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max()
      let symbol = min(17, font.pointSize)
      return ceil((title ?? 0) + symbol + 32)
    }
  }

  extension UIButton.Configuration {
    fileprivate mutating func setSymbol(_ name: String, besideTitle: Bool, plain: Bool) {
      let font = UIFont.preferredFont(forTextStyle: besideTitle ? .footnote : .body)
      let bareSize: CGFloat = plain ? 14 : 22
      image = name.isEmpty ? nil : UIImage(systemName: name)
      preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
        pointSize: min(besideTitle ? 17 : bareSize, font.pointSize),
        weight: .semibold
      )
    }

    @MainActor
    fileprivate mutating func setTitle(_ text: String) {
      title = text
      titleLineBreakMode = .byTruncatingTail
      imagePadding = 4

      let titleFont = PanelButtons.titleFont
      titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { value in
        var result = value
        result.font = titleFont
        return result
      }
    }
  }

  extension PanelButton {
    fileprivate func apply(
      _ symbol: String,
      label: String,
      title: String? = nil,
      style: Style = .quiet
    ) {
      let next = Look(label: label, title: title, style: style)
      guard look != next else {
        return
      }

      let turnsIntoAnother = look.map { $0.style != style && ($0.style == .bare || style == .bare) }
      look = next

      let plain = style == .player
      var configuration = Self.configuration(for: style)
      configuration.cornerStyle = .capsule
      configuration.contentInsets = NSDirectionalEdgeInsets(
        top: 4,
        leading: 6,
        bottom: 4,
        trailing: 6
      )
      configuration.setSymbol(symbol, besideTitle: title != nil, plain: plain)
      if let title {
        configuration.setTitle(title)
      }

      switch style {
      case .quiet:
        // One accent leads to the result. Everything else stays quiet.
        configuration.baseForegroundColor = .label
        if symbol == "sparkles" {
          configuration.imageColorTransformer = UIConfigurationColorTransformer { _ in .tintColor }
        }
      case .player, .bare:
        configuration.baseForegroundColor = .label
      case .recording:
        configuration.baseBackgroundColor = .systemRed
      case .prominent:
        break
      }

      exchange(for: configuration, dissolves: turnsIntoAnother == true)
      accessibilityLabel = label
    }

    private func exchange(for style: UIButton.Configuration, dissolves: Bool) {
      let animated = isPresentedInPanel && !isHidden && !UIAccessibility.isReduceMotionEnabled
      let previousImage = configuration?.image
      let changesTitle = configuration?.title != style.title

      let retitled = changesTitle && style.title != nil && configuration?.title != nil
      if animated && (retitled || dissolves) {
        // The width changes at once as well, so the previous capsule fades over the new one.
        dissolve(departingCopy())
      }

      UIView.performWithoutAnimation {
        // UIKit would send the old title across the panel while the button itself moves.
        configuration = style
        layoutIfNeeded()
      }

      if animated && previousImage == nil {
        // The image view still holds a symbol from before the button went without one.
        imageView?.layer.add(.appearance(duration: 0.18), forKey: "composerSymbol")
      } else if animated && previousImage != style.image {
        // The previous symbol stays under the new one, so a quick change never leaves a gap.
        let exchange = CATransition()
        exchange.type = .fade
        exchange.duration = 0.18
        imageView?.layer.add(exchange, forKey: "composerSymbol")
      }

      if animated && changesTitle {
        titleLabel?.layer.add(.appearance(duration: 0.18), forKey: "composerTitle")
      }
    }

    private static func configuration(for style: Style) -> UIButton.Configuration {
      guard style != .player, style != .bare else {
        return .plain()
      }

      let primary = style != .quiet
      if #available(iOS 26, macCatalyst 26, *), !UIAccessibility.isReduceTransparencyEnabled {
        return primary ? .prominentGlass() : .glass()
      }

      return primary ? .filled() : .gray()
    }
  }
#endif
