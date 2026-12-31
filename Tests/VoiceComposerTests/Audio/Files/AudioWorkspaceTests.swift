import Foundation
import Testing

@testable import VoiceComposerDictation

struct AudioWorkspaceTests {
  @Test
  func cleanupProtectsReadersAndHostCopies() throws {
    // given
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? manager.removeItem(at: root) }

    let workspace = try AudioWorkspace(root: root)
    let reader = AudioScratchFile(in: workspace, format: "m4a")
    let abandoned = root.appending(path: UUID().uuidString)
    try manager.createDirectory(at: abandoned, withIntermediateDirectories: true)
    try Data().write(to: abandoned.appending(path: ".owner"))

    let orphan = abandoned.appending(path: "voice-\(UUID().uuidString).caf")
    let copy = abandoned.appending(path: "saved.m4a")
    let data = Data([1, 2, 3])
    for url in [reader.url, orphan, copy] {
      try data.write(to: url)
    }

    // when
    AudioWorkspace.removeOrphans(in: root)

    // then
    #expect(try Data(contentsOf: reader.url) == data)
    #expect(try Data(contentsOf: copy) == data)
    #expect(!manager.fileExists(atPath: orphan.path))
  }
}
