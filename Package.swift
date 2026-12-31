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
    .library(name: "VoiceComposer", targets: ["VoiceComposer"]),
    .library(name: "VoiceComposerDictation", targets: ["VoiceComposerDictation"]),
    .library(name: "VoiceComposerProofreading", targets: ["VoiceComposerProofreading"]),
  ],
  targets: [
    .target(name: "VoiceComposerAudioIO"),
    .target(
      name: "VoiceComposerDictation",
      dependencies: ["VoiceComposerAudioIO"],
      resources: [.copy("PrivacyInfo.xcprivacy")],
      swiftSettings: swiftSettings
    ),
    .target(name: "VoiceComposerProofreading", swiftSettings: swiftSettings),
    .target(
      name: "VoiceComposer",
      dependencies: ["VoiceComposerDictation", "VoiceComposerProofreading"],
      resources: [
        .process("Presentation/Localization"),
        .process("Presentation/Effects/VoiceDust.metal.txt"), .process("Glow/Shaders"),
        .copy("PrivacyInfo.xcprivacy"),
      ],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "VoiceComposerProofreadingTests",
      dependencies: ["VoiceComposerProofreading"],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "VoiceComposerTests",
      dependencies: [
        "VoiceComposer", "VoiceComposerAudioIO", "VoiceComposerDictation",
        "VoiceComposerProofreading",
      ],
      swiftSettings: swiftSettings
    ),
  ]
)
