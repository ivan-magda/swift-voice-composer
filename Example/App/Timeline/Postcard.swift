import SwiftUI

/// A local illustration keeps the chat usable without network access or photo permissions.
struct Postcard: View {
  var body: some View {
    Canvas { context, size in
      context.scaleBy(x: size.width / 300, y: size.height / 170)

      let sky = Gradient(colors: [
        Color(red: 0.51, green: 0.60, blue: 0.91),
        Color(red: 0.99, green: 0.71, blue: 0.68),
        Color(red: 1, green: 0.88, blue: 0.61),
      ])
      context.fill(
        Path(CGRect(x: 0, y: 0, width: 300, height: 170)),
        with: .linearGradient(sky, startPoint: .zero, endPoint: CGPoint(x: 0, y: 112))
      )
      context.fill(
        Path(ellipseIn: CGRect(x: 180, y: 36, width: 54, height: 54)),
        with: .color(Color(red: 1, green: 0.93, blue: 0.77))
      )

      hills(in: &context)
      railway(in: &context)
    }
    .aspectRatio(300.0 / 170.0, contentMode: .fit)
    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    .accessibilityElement()
    .accessibilityLabel("A red train crossing the valley at sunset")
  }
}

// MARK: - Landscape

extension Postcard {
  private func hills(in context: inout GraphicsContext) {
    let mountain = Path { path in
      path.move(to: CGPoint(x: 0, y: 80))
      path.addLine(to: CGPoint(x: 56, y: 38))
      path.addLine(to: CGPoint(x: 86, y: 58))
      path.addLine(to: CGPoint(x: 100, y: 51))
      path.addLine(to: CGPoint(x: 183, y: 91))
      path.addLine(to: CGPoint(x: 260, y: 57))
      path.addLine(to: CGPoint(x: 300, y: 70))
      path.addLine(to: CGPoint(x: 300, y: 170))
      path.addLine(to: CGPoint(x: 0, y: 170))
    }

    context.fill(mountain, with: .color(Color(red: 0.55, green: 0.50, blue: 0.73)))

    let valley = Path { path in
      path.move(to: CGPoint(x: 0, y: 52))
      path.addCurve(
        to: CGPoint(x: 300, y: 43),
        control1: CGPoint(x: 154, y: 155),
        control2: CGPoint(x: 193, y: 117)
      )
      path.addLine(to: CGPoint(x: 300, y: 170))
      path.addLine(to: CGPoint(x: 0, y: 170))
    }

    context.fill(valley, with: .color(Color(red: 0.32, green: 0.35, blue: 0.64)))
  }

  private func railway(in context: inout GraphicsContext) {
    let bridge = Path { path in
      path.move(to: CGPoint(x: 0, y: 106))
      path.addLine(to: CGPoint(x: 0, y: 170))
      for offset in stride(from: 0, to: 300, by: 60) {
        let edge = CGFloat(offset)
        path.addLine(to: CGPoint(x: edge + 5, y: 170))
        path.addLine(to: CGPoint(x: edge + 5, y: 143))
        path.addArc(
          center: CGPoint(x: edge + 30, y: 143),
          radius: 25,
          startAngle: .degrees(180),
          endAngle: .zero,
          clockwise: false
        )
        path.addLine(to: CGPoint(x: edge + 55, y: 170))
      }

      path.addLine(to: CGPoint(x: 300, y: 170))
      path.addLine(to: CGPoint(x: 300, y: 106))
    }

    context.fill(bridge, with: .color(Color(red: 0.10, green: 0.15, blue: 0.33)))

    for index in 0..<3 {
      let car = CGRect(x: 40 + 48 * index, y: 90, width: 46, height: 16)
      context.fill(
        Path(roundedRect: car, cornerRadius: 3),
        with: .color(Color(red: 0.95, green: 0.29, blue: 0.23))
      )

      for column in 0..<5 {
        let window = CGRect(x: car.minX + 4 + CGFloat(8 * column), y: 93, width: 6, height: 7)
        context.fill(Path(window), with: .color(Color(red: 1, green: 0.93, blue: 0.77)))
      }
    }
  }
}
