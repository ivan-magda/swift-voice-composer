import AVFoundation
import Foundation

#if os(macOS)
  import AppKit
  import CoreAudio
#else
  import UIKit
#endif

/// One owner across windows. Playback also acquires the lease, since changing the shared
/// audio session category underneath another window's recording can stop its input.
@MainActor
final class AudioAccess {
  private static weak var owner: AudioAccess?
  private static var teardown: Task<Void, Never>?

  let hardware = AudioHardware()
  private(set) var shutdown: Task<Void, Never>?

  private(set) var stopError: any Error = CancellationError()
  private let operation: AudioOperation
  private var grant: AudioSessionGrant?
  private var cancelPermission: (() -> Void)?
  private var onInterruption: (@MainActor @Sendable () -> Void)?
  private var removeObservers: [() -> Void] = []

  init(
    for operation: AudioOperation,
    onInterruption: (@MainActor @Sendable () -> Void)? = nil
  ) throws {
    guard Self.owner == nil else {
      throw operation == .record ? VoiceComposerError.microphoneBusy : .audioAccessDenied
    }

    self.operation = operation
    self.onInterruption = onInterruption
    Self.owner = self

    #if os(macOS)
      observe(NSWorkspace.willSleepNotification, in: NSWorkspace.shared.notificationCenter)
      _ = Self.defaultDeviceObservers
    #else
      observe(UIApplication.didEnterBackgroundNotification)
    #endif
  }

  func prepare(
    management: AudioSessionManagement,
    onInterruption: @escaping @MainActor @Sendable () -> Void
  ) async throws {
    self.onInterruption = onInterruption
    await Self.teardown?.value
    try checkOwnership()

    #if !os(macOS)
      observeInterruptions()
    #endif

    if case .manual(let request) = management {
      try await acquireGrant(request)
    }

    if operation == .record {
      let granted = try await permission(Self.microphonePermission)

      guard granted else {
        throw VoiceComposerError.microphoneAccessDenied
      }
    }

    #if os(macOS)
      await Self.defaultDeviceObservers.value
      try checkOwnership()
    #endif

    try await hardware.prepare(for: operation, management: management) { [weak self] in
      // Tearing down the engine on its own notification queue can deadlock.
      Task { @MainActor in
        self?.interrupt()
      }
    }

    try checkOwnership()

    #if !os(macOS)
      observeRouteChanges()
    #endif
  }

  func checkOwnership() throws {
    try Task.checkCancellation()
    guard Self.owner === self else {
      throw stopError
    }
  }

  func release(reason: VoiceComposerError? = nil) {
    guard Self.owner === self else {
      return
    }

    if let reason {
      stopError = reason
    }

    Self.owner = nil
    cancelPermission?()
    onInterruption = nil

    for remove in removeObservers {
      remove()
    }

    removeObservers.removeAll()

    // A new owner can reserve immediately, but must not activate before deactivation finishes.
    let stopped = Task { [hardware] in
      await hardware.stop()
    }

    shutdown = stopped

    // The next operation must respect the host's release. Finalizing this draft
    // only requires the engine to stop, even when the host is still busy.
    Self.teardown = Task { [previous = Self.teardown, grant] in
      await previous?.value
      await stopped.value
      await grant?.release()
    }

    grant = nil
  }
}

// MARK: - Permissions

extension AudioAccess {
  private func acquireGrant(
    _ request: @escaping @MainActor @Sendable (AudioOperation) async -> AudioSessionGrant?
  ) async throws {
    let granted = try await permission { [weak self, operation] in
      guard let grant = await request(operation) else {
        return false
      }

      // The app may finish activating its session after a cancellation or window switch.
      guard let self, Self.owner === self else {
        await grant.release()
        return false
      }

      self.grant = grant
      return true
    }

    guard granted else {
      throw VoiceComposerError.audioAccessDenied
    }
  }

  /// Neither a system alert nor a suspended host handler has to respond to cancellation.
  private func permission(
    _ request: @escaping @MainActor @Sendable () async -> Bool
  ) async throws -> Bool {
    let (answers, signal) = AsyncStream<Bool>.makeStream()
    let prompt = Task {
      if !Task.isCancelled {
        signal.yield(await request())
      }

      signal.finish()
    }

    cancelPermission = {
      prompt.cancel()
      signal.finish()
    }

    defer {
      cancelPermission?()
      cancelPermission = nil
    }

    let answer = await answers.first { @Sendable _ in true }
    try checkOwnership()
    guard let answer else {
      throw CancellationError()
    }

    return answer
  }

  private static func microphonePermission() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized:
      return true
    case .notDetermined:
      let description = Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription")
      guard let description = description as? String, !description.isEmpty else {
        return false
      }

      return await AVCaptureDevice.requestAccess(for: .audio)
    default:
      return false
    }
  }
}

// MARK: - Interruptions

extension AudioAccess {
  func interrupt() {
    guard Self.owner === self else {
      return
    }

    let notify = onInterruption
    release(reason: operation == .record ? .recordingInterrupted : nil)
    notify?()
  }

  #if !os(macOS)
    private func observeInterruptions() {
      observe(AVAudioSession.mediaServicesWereLostNotification)
      observe(AVAudioSession.mediaServicesWereResetNotification)

      #if compiler(>=6.4)
        if #available(iOS 27, macCatalyst 27, *) {
          observe(AVAudioSession.didBecomeInactiveNotification)
          return
        }
      #endif
      observe(AVAudioSession.interruptionNotification) { notification in
        let type = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        return type == AVAudioSession.InterruptionType.began.rawValue
      }
    }
  #endif

  private func observe(
    _ name: Notification.Name,
    in center: NotificationCenter = .default,
    when interrupted: @escaping @Sendable (Notification) -> Bool = { _ in true }
  ) {
    let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] event in
      guard interrupted(event) else {
        return
      }

      Task { @MainActor in
        self?.interrupt()
      }
    }

    removeObservers.append {
      center.removeObserver(token)
    }
  }

  #if os(macOS)
    // Core Audio retains the registered block. Bridging a Swift closure for removal
    // can produce a different block, so install each device observer once per process.
    private static let defaultDeviceObservers = Task { @concurrent in
      for operation in [AudioOperation.record, .play] {
        let selector =
          operation == .record
          ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice

        var address = AudioObjectPropertyAddress(
          mSelector: selector,
          mScope: kAudioObjectPropertyScopeGlobal,
          mElement: kAudioObjectPropertyElementMain
        )

        let system = AudioObjectID(kAudioObjectSystemObject)
        AudioObjectAddPropertyListenerBlock(system, &address, .main) { @Sendable _, _ in
          MainActor.assumeIsolated {
            if let owner = AudioAccess.owner, owner.operation == operation {
              owner.interrupt()
            }
          }
        }
      }
    }
  #else
    private func observeRouteChanges() {
      observe(AVAudioSession.routeChangeNotification) { notification in
        let value = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        guard let value, let reason = AVAudioSession.RouteChangeReason(rawValue: value) else {
          return false
        }

        return reason != .categoryChange && reason != .unknown
      }
    }
  #endif
}
