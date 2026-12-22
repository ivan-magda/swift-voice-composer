import Darwin
import Foundation

/// A directory shared by the immutable segments and exports of one draft.
/// Its advisory lock outlives the UI when a reader still owns a file.
final class AudioWorkspace: Sendable {
  static let root = FileManager.default.temporaryDirectory.appending(path: "VoiceComposer")
  private static let marker = ".owner"

  let directory: URL
  private let descriptor: Int32

  init(root: URL = AudioWorkspace.root) throws {
    directory = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700]
    )

    // Publish the marker only after acquiring the lock. O_CREAT may expose the path
    // to another process before O_EXLOCK has taken effect.
    let staging = directory.appending(path: ".opening")
    let marker = directory.appending(path: Self.marker)
    let lock = open(staging.path, O_CREAT | O_EXCL | O_WRONLY | O_EXLOCK | O_CLOEXEC, 0o600)
    guard lock >= 0, rename(staging.path, marker.path) == 0 else {
      let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      if lock >= 0 {
        unlink(staging.path)
        close(lock)
      }
      rmdir(directory.path)
      throw error
    }

    descriptor = lock
  }

  deinit {
    Self.release(directory, descriptor: descriptor)
  }

  static func removeOrphans(in root: URL = root) {
    let directories = try? FileManager.default.contentsOfDirectory(
      at: root,
      includingPropertiesForKeys: [.isSymbolicLinkKey]
    )

    for directory in directories ?? [] where UUID(uuidString: directory.lastPathComponent) != nil {
      let values = try? directory.resourceValues(forKeys: [.isSymbolicLinkKey])
      guard values?.isSymbolicLink == false else {
        continue
      }

      let marker = directory.appending(path: Self.marker)
      let lock = open(marker.path, O_RDONLY | O_EXLOCK | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
      guard lock >= 0 else {
        continue
      }

      // Remove only our files. A copy made by the app must survive even inside this directory.
      let files = try? FileManager.default.contentsOfDirectory(
        at: directory,
        includingPropertiesForKeys: nil
      )
      for file in files ?? [] where owns(file) {
        unlink(file.path)
      }
      release(directory, descriptor: lock)
    }
  }
}

// MARK: - Lock ownership

extension AudioWorkspace {
  private static func owns(_ url: URL) -> Bool {
    let name = url.deletingPathExtension().lastPathComponent
    return (url.pathExtension == "caf" || url.pathExtension == "m4a")
      && name.hasPrefix("voice-")
      && UUID(uuidString: String(name.dropFirst("voice-".count))) != nil
  }

  private static func release(_ directory: URL, descriptor: Int32) {
    unlink(directory.appending(path: marker).path)
    rmdir(directory.path)
    close(descriptor)
  }
}

final class AudioScratchFile: Sendable {
  let workspace: AudioWorkspace
  let url: URL

  init(in workspace: AudioWorkspace, format: String) {
    self.workspace = workspace
    url = workspace.directory.appending(path: "voice-\(UUID().uuidString).\(format)")
  }

  deinit {
    unlink(url.path)
  }
}

func audioFileError(_ error: Error, fallback: VoiceComposerError) -> VoiceComposerError {
  let failure = error as NSError
  let diskFull = -34  // dskFulErr from the audio file services.

  switch (failure.domain, failure.code) {
  case (NSPOSIXErrorDomain, Int(ENOSPC)), (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError),
    (NSOSStatusErrorDomain, diskFull), ("com.apple.coreaudio.avfaudio", diskFull):
    return .insufficientStorage
  default:
    if let error = error as? VoiceComposerError {
      return error
    }
    // Audio file services often report a full disk as a failed seek.
    return isStorageFull ? .insufficientStorage : fallback
  }
}

private var isStorageFull: Bool {
  let path = FileManager.default.temporaryDirectory.path
  let attributes = try? FileManager.default.attributesOfFileSystem(forPath: path)
  guard let free = attributes?[.systemFreeSize] as? NSNumber else {
    return false
  }

  return free.int64Value < 1_000_000
}
