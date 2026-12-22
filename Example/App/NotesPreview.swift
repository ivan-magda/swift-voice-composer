import SwiftUI

struct NotesPreview: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Trip notes")
        .font(.largeTitle.bold())

      Text("Notes stay here until you close this window.")
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(.bottom, 16)

      Label("Before leaving", systemImage: "sunrise")
        .font(.headline)

      Text("Charge the camera and pack a second roll of film.")
        .padding(.bottom, 8)

      Divider()
    }
  }
}
