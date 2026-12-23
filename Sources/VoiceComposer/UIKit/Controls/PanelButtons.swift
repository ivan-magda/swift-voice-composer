#if canImport(UIKit)
  import UIKit

  enum PanelRole: String, CaseIterable {
    case capture
    case remove
    case play
    case submit
    case submitText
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
    let submit = PanelButton(type: .system)
    let submitText = PanelButton(type: .system)
    let restore = PanelButton(type: .system)
    let undoEnhancement = PanelButton(type: .system)
    let enhance = PanelButton(type: .system)
    let review = PanelButton(type: .system)
    private var appearance: Appearance?

    func install(in surface: UIView, action: @escaping (PanelRole) -> Void) {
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
      offersEnhancement: Bool,
      pending: PanelButton?
    ) {
      updateAppearance(textSize)
      updateCapture(state)
      updatePlayer(state)
      updateSubmission(state, canReceive: canReceive, pending: pending)
      updateEditing(state, offersEnhancement: offersEnhancement)
    }
  }

  // MARK: - Roles

  extension PanelButtons {
    private func control(for role: PanelRole) -> UIButton {
      switch role {
      case .capture: capture
      case .remove: remove
      case .play: play
      case .submit: submit
      case .submitText: submitText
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
        control(for: role).accessibilityLabel = nil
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
        title: state.mode == .audioOnly && state.stage == .idle ? offer.title : nil,
        primary: offer != .resume,
        recording: offer == .pause
      )
      capture.updateGlyph(state)
    }

    private func updatePlayer(_ state: ComposerState) {
      remove.isHidden = !state.showsTrack
      remove.isEnabled = state.submission == nil && !(state.stage == .preparing && state.isDelayed)
      remove.apply("trash", label: ComposerLabel.delete.title)

      play.isHidden = !state.showsPlaySymbol
      play.isEnabled = state.offersPlayback

      let label: ComposerLabel = state.isPlaying ? .stop : .play
      play.apply(state.isPlaying ? "pause.fill" : "play.fill", label: label.title, plain: true)
    }

    private func updateSubmission(
      _ state: ComposerState,
      canReceive: Bool,
      pending: PanelButton?
    ) {
      submit.isPending = pending === submit
      submitText.isPending = pending === submitText

      let direct = state.showsPlayer && state.usesDirectActions
      let format = state.primaryFormat
      let symbol = state.configuration.submitAction == .save ? "checkmark" : "arrow.up"

      let single = state.showsPlayer && !state.showsPicker && !direct
      let singleTitle = single ? state.actionTitle(for: format) : nil

      submit.isHidden = !state.showsPlayer && state.stage != .editing
      submit.isEnabled = submit.isPending || (canReceive && state.canSubmit(format))
      submit.apply(
        symbol,
        label: state.actionTitle(for: format),
        title: direct ? ComposerLabel.audio.title : singleTitle,
        primary: true
      )

      submitText.isHidden = !direct
      submitText.isEnabled = submitText.isPending || (canReceive && state.canSubmit(.text))
      submitText.apply(
        symbol,
        label: state.actionTitle(for: .text),
        title: ComposerLabel.text.title,
        primary: true
      )
    }

    private func updateEditing(_ state: ComposerState, offersEnhancement: Bool) {
      restore.isHidden = !state.canReturn
      restore.apply("waveform", label: ComposerLabel.restore.title)

      undoEnhancement.isHidden = !state.canUndoEnhancement
      undoEnhancement.apply("arrow.uturn.backward", label: ComposerLabel.undoEnhancement.title)

      let improving = state.phase == .enhancing
      let label: ComposerLabel = improving ? .cancelEnhancement : .enhance
      let title: ComposerLabel = improving ? .enhancing : .enhance

      enhance.isHidden = !improving && !offersEnhancement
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

  extension UIImage {
    /// On the tinted player the system's disabled gray disappears, and a translucent sheet
    /// darkens every symbol that it may color itself.
    fileprivate func onPlayer(enabled: Bool) -> UIImage {
      let color = UIColor.white.withAlphaComponent(enabled ? 1 : 0.5)
      return withTintColor(color, renderingMode: .alwaysOriginal)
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

  extension UIButton {
    fileprivate func apply(
      _ symbol: String,
      label: String,
      title: String? = nil,
      primary: Bool = false,
      recording: Bool = false,
      plain: Bool = false
    ) {
      guard accessibilityLabel != label || configuration?.title != title else {
        return
      }

      var style = Self.composerStyle(primary: primary, plain: plain)
      style.cornerStyle = .capsule
      style.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6)
      style.setSymbol(symbol, besideTitle: title != nil, plain: plain)
      if let title {
        style.setTitle(title)
      }

      if !primary && !plain {
        // One accent leads to the result. Everything else stays quiet.
        style.baseForegroundColor = .label
        if symbol == "sparkles" {
          style.imageColorTransformer = UIConfigurationColorTransformer { _ in .tintColor }
        }
      }

      if plain {
        style.image = style.image?.onPlayer(enabled: isEnabled)
        configurationUpdateHandler = { button in
          let image = button.configuration?.image
          button.configuration?.image = image?.onPlayer(enabled: button.isEnabled)
        }
      }

      if recording {
        style.baseBackgroundColor = .systemRed
      }

      exchange(for: style)
      accessibilityLabel = label
    }

    private func exchange(for style: UIButton.Configuration) {
      let animated = isPresentedInPanel && !isHidden && !UIAccessibility.isReduceMotionEnabled
      let previousImage = configuration?.image
      let changesTitle = configuration?.title != style.title

      if animated, changesTitle, style.title != nil, configuration?.title != nil,
        let button = self as? PanelButton
      {
        // The width changes at once as well, so the previous capsule fades over the new one.
        button.dissolve(button.departingCopy())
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

    private static func composerStyle(primary: Bool, plain: Bool) -> UIButton.Configuration {
      if plain {
        return .plain()
      }

      if #available(iOS 26, macCatalyst 26, *), !UIAccessibility.isReduceTransparencyEnabled {
        return primary ? .prominentGlass() : .glass()
      }

      return primary ? .filled() : .gray()
    }
  }
#endif
