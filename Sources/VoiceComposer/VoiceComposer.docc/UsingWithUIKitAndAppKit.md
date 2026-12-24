# Using with UIKit and AppKit

Add the bar at the bottom of a document and accept results in a delegate.

## Add the view

``VoiceComposerView`` sizes itself. Its transcript floats above the bar, so it needs a container that covers the space above. The container must be an ancestor of the bar:

```swift
import UIKit
import VoiceComposer

final class ChatViewController: UIViewController, VoiceComposerViewDelegate {
  private lazy var composer = VoiceComposerView(overlayContainer: view)

  override func viewDidLoad() {
    super.viewDidLoad()

    composer.delegate = self
    composer.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(composer)

    NSLayoutConstraint.activate([
      composer.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      composer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      composer.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
    ])
  }

  func voiceComposerView(
    _ view: VoiceComposerView,
    submit output: VoiceComposerOutput
  ) async throws {
    // Store the result.
  }
}
```

In AppKit, the code is the same with `NSViewController`. Pin the bar to the bottom of the view, because there is no keyboard layout guide.

The view keeps weak references to its delegate and container. Without a delegate, the submit buttons are disabled.

## Read and set the text

``VoiceComposerView/text`` holds what the user typed or edited. To save it as the user types, implement ``VoiceComposerViewDelegate/voiceComposerViewDidChangeText(_:)``. It isn't called when you set the text yourself.

## Add your own buttons

Set `leadingView` and `trailingView` to place controls beside the text. On iOS they stand next to the field. On the Mac they stand inside the card, so use controls without a background, up to 28 points tall.

```swift
composer.leadingView = attachButton
```

The composer hides and shows these views itself. To remove one, set the property to `nil`.

## Keep a draft when the view goes away

Pass a ``VoiceComposerSession`` that outlives the view. A new view with the same session shows the same draft:

```swift
let composer = VoiceComposerView(overlayContainer: view, session: conversation.session)
```

## Use the keyboard

On the Mac and on an iPad with a keyboard, Command-Return sends the primary format, and Option-Command-Return sends the other one.
