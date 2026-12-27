#if canImport(UIKit)
  import UIKit

  // MARK: - Announcements

  extension ComposerSurface {
    func announceChanges(from previous: ComposerState) {
      guard presented, UIAccessibility.isVoiceOverRunning else {
        return
      }

      if state.stage == .reviewing && previous.stage != .reviewing {
        UIAccessibility.post(notification: .layoutChanged, argument: actions.play)
      }

      if state.isOpening && !previous.isOpening {
        UIAccessibility.post(
          notification: .announcement,
          argument: ComposerLabel.preparing.title
        )
      } else if let status = state.status, previous.status != status {
        UIAccessibility.post(notification: .announcement, argument: status.title)
      } else if previous.voice?.awaitingPresentation == true && state.canEdit {
        UIAccessibility.post(notification: .announcement, argument: ComposerLabel.edit.title)
      }
    }
  }

  // MARK: - System settings

  extension ComposerSurface {
    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
      super.traitCollectionDidChange(previous)
      let size = traitCollection.preferredContentSizeCategory
      if previous?.preferredContentSizeCategory != size {
        refreshControls()
      }
    }

    func observeAppearance() {
      let changes = [
        UIAccessibility.reduceTransparencyStatusDidChangeNotification,
        UIAccessibility.reduceMotionStatusDidChangeNotification,
      ]

      for change in changes {
        NotificationCenter.default.addObserver(
          self,
          selector: #selector(refreshControls),
          name: change,
          object: nil
        )
      }
    }

    @objc private func refreshControls() {
      updateControls(from: state)
      setNeedsLayout()
    }
  }
#endif
