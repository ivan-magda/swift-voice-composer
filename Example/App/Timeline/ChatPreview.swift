import SwiftUI

struct ChatPreview: View {
  var body: some View {
    VStack(spacing: 14) {
      VStack(spacing: 4) {
        Text("Maya")
          .font(.headline)
        Text("This chat is local to this window.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
      .padding(.vertical, 8)

      Bubble {
        Text("Remember this spot? We should go back tomorrow.")
      }

      Postcard()
        .frame(maxWidth: 300)
        .padding(.trailing, 40)
        .frame(maxWidth: .infinity, alignment: .leading)

      Bubble(outgoing: true) {
        Text("Yes! I’ll bring my camera.")
      }

      Bubble {
        Text("When and where should we meet?")
      }
    }
  }
}
