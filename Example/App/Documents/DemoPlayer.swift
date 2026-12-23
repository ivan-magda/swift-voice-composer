import AVFAudio
import Combine
import Foundation

/// Plays the copy accepted by the app, independent of the composer's draft player.
@MainActor
final class DemoPlayer: NSObject, ObservableObject {
  @Published private(set) var playing: URL?
  @Published var failed = false

  private var player: AVAudioPlayer?

  func toggle(_ recording: DemoRecording) {
    let shouldPlay = playing != recording.url
    stop()
    guard shouldPlay else {
      return
    }

    do {
      #if !os(macOS)
        // Capture may have left the shared session configured for the phone receiver.
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
      #endif
      let player = try AVAudioPlayer(contentsOf: recording.url)
      player.delegate = self
      guard player.play() else {
        failed = true
        return
      }

      self.player = player
      playing = recording.url
    } catch {
      failed = true
    }
  }

  func stop() {
    player?.stop()
    player = nil
    playing = nil
  }
}

// MARK: - Playback Events

extension DemoPlayer: @MainActor AVAudioPlayerDelegate {
  func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    guard player === self.player else {
      return
    }

    stop()
    failed = !flag
  }

  func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
    guard player === self.player else {
      return
    }

    stop()
    failed = true
  }
}
