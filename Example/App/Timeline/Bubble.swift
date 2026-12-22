import SwiftUI

struct Bubble<Content: View>: View {
  var outgoing = false
  @ViewBuilder var content: () -> Content

  var body: some View {
    content()
      .padding(.horizontal, 15)
      .padding(.vertical, 10)
      .foregroundStyle(outgoing ? Color.white : Color.primary)
      .background(
        outgoing ? Color(red: 0.16, green: 0.31, blue: 0.78) : Color.secondary.opacity(0.14),
        in: RoundedRectangle(cornerRadius: 20, style: .continuous)
      )
      .padding(outgoing ? .leading : .trailing, 40)
      .frame(maxWidth: .infinity, alignment: outgoing ? .trailing : .leading)
  }
}
