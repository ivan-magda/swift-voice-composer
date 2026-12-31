/// What the composer needs the audio session for.
public enum AudioOperation: Sendable, Equatable {
  /// Recording a new take.
  case record

  /// Playing back the draft.
  case play
}

/// Who sets up the shared audio session for recording and playback.
///
/// Only one composer in the app can record or play at a time, whichever option you choose.
public enum AudioSessionManagement: Sendable {
  /// The composer activates `AVAudioSession` for each operation and deactivates it afterward.
  ///
  /// It uses the `playAndRecord` category for recording and `playback` for playback. It notifies
  /// other apps on deactivation but doesn't restore your previous category. Native macOS has no
  /// shared audio session, so there is nothing to set up.
  case automatic

  /// Your app sets up the audio session.
  ///
  /// The composer calls the function on the main actor before each take and each start of
  /// playback, including after a seek during playback. Activate your session and return a new
  /// grant, or return `nil` to refuse. A refusal is reported as
  /// ``VoiceComposerError/audioAccessDenied``.
  ///
  /// ```swift
  /// configuration.audioSessionManagement = .manual { operation in
  ///   guard let token = await audioCoordinator.acquire(operation) else {
  ///     return nil
  ///   }
  ///
  ///   return AudioSessionGrant {
  ///     await audioCoordinator.release(token)
  ///   }
  /// }
  /// ```
  ///
  /// Requests can overlap when the user cancels one and starts another. Count the grants and
  /// deactivate the session only after the last one is released. To take the session back
  /// during an operation, call `VoiceComposerSession.revokeAudioAccess()`.
  ///
  /// The function is also called on macOS. The system still asks for microphone access separately.
  case manual(@MainActor @Sendable (AudioOperation) async -> AudioSessionGrant?)
}

/// Permission to use your app's audio session for one operation.
///
/// Return a new grant for each request to ``AudioSessionManagement/manual(_:)``.
public struct AudioSessionGrant: Sendable {
  let release: @MainActor @Sendable () async -> Void

  /// Creates a grant with a function that releases it.
  ///
  /// The composer calls the function once, on the main actor, after it stops using audio. It also
  /// releases a grant that arrives after the operation was cancelled. A newer grant may be active
  /// by then, so release only what belongs to this one.
  ///
  /// The next operation waits until the function returns.
  ///
  /// - Parameter onRelease: Releases the resources behind this grant.
  public init(onRelease: @escaping @MainActor @Sendable () async -> Void) {
    self.release = onRelease
  }
}
