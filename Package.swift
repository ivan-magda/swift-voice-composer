// swift-tools-version: 6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

let package = Package(
  name: "swift-voice-composer",
  defaultLocalization: "en",
  platforms: [.iOS(.v16), .macOS(.v13), .macCatalyst(.v16)],
  products: [
    .library(name: "VoiceComposer", targets: ["VoiceComposer"])
  ],
  targets: [
    .target(
      name: "VoiceComposer",
      resources: [.process("Presentation/en.lproj"), .process("Presentation/ru.lproj")],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "VoiceComposerTests",
      dependencies: ["VoiceComposer"],
      swiftSettings: swiftSettings
    ),
  ]
)
