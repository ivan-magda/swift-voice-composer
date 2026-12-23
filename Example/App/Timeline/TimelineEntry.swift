import SwiftUI

struct TimelineEntry: View {
  let kind: DemoDocument.Kind
  let entry: DemoEntry
  @ObservedObject var player: DemoPlayer

  var body: some View {
    if kind == .chat {
      Bubble(outgoing: true) {
        content
      }
    } else {
      VStack(alignment: .leading, spacing: 6) {
        Text(entry.date, format: .dateTime.hour().minute())
          .font(.caption)
          .foregroundStyle(.secondary)

        content

        Divider()
          .padding(.top, 8)
      }
    }
  }

  @ViewBuilder
  private var content: some View {
    switch entry.content {
    case .text(let text):
      Text(verbatim: text)
        .textSelection(.enabled)
        .accessibilityIdentifier("demo.acceptedText")
    case .audio(let recording):
      let playing = player.playing == recording.url

      Button {
        player.toggle(recording)
      } label: {
        HStack(spacing: 12) {
          Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill")
            .font(.title)
          Image(systemName: "waveform")
            .font(.title3)
          Text(recording.duration, format: .time(pattern: .minuteSecond))
            .monospacedDigit()
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(playing ? "Stop recording playback" : "Play recording")
      .accessibilityValue(Text(recording.duration, format: .units(width: .wide)))
      .accessibilityIdentifier("demo.acceptedAudio")
    }
  }
}
