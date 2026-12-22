// swift-tools-version: 6.2
import PackageDescription

let swiftSettings: [SwiftSetting] = [
  .enableUpcomingFeature("InferIsolatedConformances"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

let package = Package(
  name: "swift-voice-composer",
  platforms: [.iOS(.v16), .macOS(.v13), .macCatalyst(.v16)],
  products: [
    .library(name: "VoiceComposer", targets: ["VoiceComposer"])
  ],
  targets: [
    .target(
      name: "VoiceComposer",
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "VoiceComposerTests",
      dependencies: ["VoiceComposer"],
      swiftSettings: swiftSettings
    ),
  ]
)
