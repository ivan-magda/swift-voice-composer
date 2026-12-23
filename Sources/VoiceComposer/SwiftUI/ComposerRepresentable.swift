import SwiftUI

#if os(macOS)
  import AppKit
  typealias ComposerViewRepresentable = NSViewRepresentable
#else
  import UIKit
  typealias ComposerViewRepresentable = UIViewRepresentable
#endif

struct ComposerRepresentable<Leading: View, Trailing: View>: ComposerViewRepresentable {
  @Binding var text: String
  let hasBinding: Bool
  @Binding var height: CGFloat
  let configuration: VoiceComposerConfiguration
  let session: VoiceComposerSession?
  let leading: Leading?
  let trailing: Trailing?
  let onError: (@MainActor (VoiceComposerError) -> Void)?
  let onSubmit: SubmissionHandler

  func makeCoordinator() -> ComposerCoordinator {
    ComposerCoordinator(onSubmit: onSubmit)
  }

  #if os(macOS)
    func makeNSView(context: Context) -> ComposerContainer {
      makeContainer(context)
    }

    func updateNSView(_ nsView: ComposerContainer, context: Context) {
      update(nsView, context: context)
    }

    static func dismantleNSView(_ nsView: ComposerContainer, coordinator: ComposerCoordinator) {
      coordinator.dismantle(nsView)
    }
  #else
    func makeUIView(context: Context) -> ComposerContainer {
      makeContainer(context)
    }

    func updateUIView(_ uiView: ComposerContainer, context: Context) {
      update(uiView, context: context)
    }

    static func dismantleUIView(_ uiView: ComposerContainer, coordinator: ComposerCoordinator) {
      coordinator.dismantle(uiView)
    }
  #endif
}

// MARK: - Native panel

extension ComposerRepresentable {
  private func makeContainer(_ context: Context) -> ComposerContainer {
    let container = ComposerContainer()
    let composer = VoiceComposerView(
      overlayContainer: container,
      configuration: configuration,
      session: session
    )
    composer.delegate = context.coordinator
    container.install(composer, inset: $height)
    return container
  }

  private func update(_ container: ComposerContainer, context: Context) {
    guard let composer = container.composer else {
      return
    }

    composer.configuration = configuration
    context.coordinator.update(
      composer,
      text: hasBinding ? $text : nil,
      onError: onError,
      onSubmit: onSubmit
    )

    updateAccessory(
      leading?.environment(\.self, context.environment),
      in: composer,
      at: \.leadingView
    )
    updateAccessory(
      trailing?.environment(\.self, context.environment),
      in: composer,
      at: \.trailingView
    )
  }

  private func updateAccessory<Content: View>(
    _ content: Content?,
    in composer: VoiceComposerView,
    at slot: ReferenceWritableKeyPath<VoiceComposerView, ComposerContainerView?>
  ) {
    guard let content else {
      if composer[keyPath: slot] != nil {
        composer[keyPath: slot] = nil
      }

      return
    }

    #if os(macOS)
      if let host = composer[keyPath: slot] as? NSHostingView<Content> {
        host.rootView = content
      } else {
        composer[keyPath: slot] = NSHostingView(rootView: content)
      }
    #else
      let configuration = UIHostingConfiguration {
        content
      }
      .margins(.all, 0)

      if let host = composer[keyPath: slot] as? any UIContentView {
        host.configuration = configuration
      } else {
        composer[keyPath: slot] = configuration.makeContentView()
      }
    #endif
  }
}
