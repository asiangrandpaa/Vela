import SwiftUI

extension Color {
  static let ember = Color(red: 0.99, green: 0.345, blue: 0.135)
  static let persimmon = Color(red: 0.89, green: 0.255, blue: 0.067)
  static let aubergine = Color(red: 0.16, green: 0.083, blue: 0.105)
  static func rgb(_ hex: Int) -> Self {
    .init(
      red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
}

/// A folded cursor at the center of four swept glass vanes. All paths use a 100 pt grid.
struct Vane: Shape {
  func path(in rect: CGRect) -> Path {
    var p = Path()
    p.move(to: .init(x: 18, y: 63))
    p.addCurve(to: .init(x: 32, y: 8), control1: .init(x: -1, y: 40), control2: .init(x: 5, y: 12))
    p.addCurve(to: .init(x: 89, y: 40), control1: .init(x: 52, y: 4), control2: .init(x: 77, y: 18))
    p.addCurve(
      to: .init(x: 55, y: 70), control1: .init(x: 79, y: 31), control2: .init(x: 54, y: 43))
    p.closeSubpath()
    return p.applying(.init(scaleX: rect.width / 100, y: rect.height / 100))
  }
}

struct Needle: Shape {
  func path(in rect: CGRect) -> Path {
    var p = Path()
    p.move(to: .init(x: 32, y: 37))
    p.addQuadCurve(to: .init(x: 38, y: 31), control: .init(x: 30, y: 29))
    p.addLine(to: .init(x: 68, y: 44))
    p.addQuadCurve(to: .init(x: 68, y: 51), control: .init(x: 75, y: 48))
    p.addLine(to: .init(x: 54, y: 54))
    p.addLine(to: .init(x: 50, y: 68))
    p.addQuadCurve(to: .init(x: 43, y: 68), control: .init(x: 47, y: 75))
    p.closeSubpath()
    return p.applying(.init(scaleX: rect.width / 100, y: rect.height / 100))
  }
}

struct VelaMark: View {
  var size: CGFloat
  var angle: Double = 0
  var pulse: CGFloat = 0
  private let colors = [
    [0xfff4bd, 0xffad31, 0xff6114], [0xffe5ae, 0xff8714, 0xff420f],
    [0xffb288, 0xff4029, 0xd42245], [0xffc591, 0xff6421, 0xff3028],
  ]
  var body: some View {
    ZStack {
      ZStack {
        ForEach(0..<4, id: \.self) { i in
          Vane()
            .fill(
              LinearGradient(
                colors: colors[i].map(Color.rgb), startPoint: .topLeading, endPoint: .bottom)
            )
            .overlay(
              Vane().stroke(
                LinearGradient(
                  colors: [.white.opacity(0.95), .white.opacity(0)], startPoint: .topLeading,
                  endPoint: .center), lineWidth: size * 0.011)
            )
            .rotationEffect(.degrees(Double(i) * 90))
        }
        Circle().fill(
          RadialGradient(
            colors: [.rgb(0xff9d20), .rgb(0xff7915), .rgb(0xff6118).opacity(0)], center: .center,
            startRadius: 0, endRadius: size * 0.386))
      }
      .compositingGroup()
      .rotationEffect(.degrees(angle - 13))
      .scaleEffect(1 + pulse * 0.075)
      .shadow(color: .rgb(0xda4412).opacity(0.23), radius: size * 0.055, y: size * 0.05)
      Needle().fill(
        LinearGradient(
          colors: [.rgb(0x592217), .rgb(0x241422)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      )
      .overlay(Needle().stroke(.white.opacity(0.45), lineWidth: size * 0.008))
      .shadow(color: .white.opacity(0.48), radius: size * 0.01, y: size * 0.013)
      .rotationEffect(.degrees(-6)).offset(x: size * 0.013, y: size * 0.012)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

struct LiveMark: View {
  let size: CGFloat
  var active = false
  var level: Double = 0
  @Environment(\.accessibilityReduceMotion) private var still
  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / 30, paused: still || !active)) { time in
      let seconds = time.date.timeIntervalSinceReferenceDate
      VelaMark(
        size: size, angle: active && !still ? sin(seconds * 2) * 11 : 0,
        pulse: active && !still ? max(0.2 + 0.16 * sin(seconds * 3), min(level, 1)) : 0)
    }
  }
}
