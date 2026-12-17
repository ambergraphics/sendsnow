import SwiftUI

/// A change of room crossfades two static paintings. The idle dashboard has no
/// animation clock, and moving the intensity slider doesn't redraw the artwork.
struct StudioBackdrop: View, Equatable {
  let page: SnowPage
  @Environment(\.accessibilityReduceMotion) private var reduced

  static func == (lhs: StudioBackdrop, rhs: StudioBackdrop) -> Bool { lhs.page == rhs.page }

  var body: some View {
    ZStack {
      Studio.plum
      Canvas { context, size in
        let paint = DuskPalette(page)
        context.scaleBy(x: size.width / 944, y: size.height / 608)
        paint.draw(in: &context)
      }
      .id(page)
      .transition(reduced ? .identity : .opacity)
    }
    .animation(reduced ? nil : .easeInOut(duration: 0.43), value: page)
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

private struct DuskPalette {
  let sky: Color
  let glow: Color
  let light: Color
  let pool: Color
  let bend: CGFloat
  let quiet: Bool
  private let bounds = CGRect(x: 0, y: 0, width: 944, height: 608)

  init(_ page: SnowPage) {
    // All colours are sRGB, ordered from the shadow at the edge to the
    // brightest part of the arc, then the reflected light at the bottom.
    let colors: (Int, Int, Int, Int, CGFloat)
    switch page {
    case .snow: colors = (0x241733, 0xD84960, 0xFFB36C, 0x7555CC, 0)
    case .send: colors = (0x311632, 0xDA4373, 0xFFAD8C, 0xAD4176, -82)
    case .friends: colors = (0x201638, 0xAB4886, 0xFF935F, 0x6E56DD, 70)
    case .pets: colors = (0x31172F, 0xC65336, 0xFFCF78, 0xA72F58, 38)
    case .history: colors = (0x241937, 0x8B509B, 0xFFA480, 0x684CB5, -46)
    case .settings: colors = (0x241939, 0x934368, 0xF79681, 0x7858BA, 90)
    }
    func rgb(_ hex: Int) -> Color {
      Color(
        .sRGB, red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
        blue: Double(hex & 255) / 255)
    }
    sky = rgb(colors.0)
    glow = rgb(colors.1)
    light = rgb(colors.2)
    pool = rgb(colors.3)
    bend = colors.4
    quiet = page == .settings
  }

  func draw(in c: inout GraphicsContext) {
    let canvas = Path(bounds)
    c.fill(canvas, with: .color(sky))
    func bloom(_ color: Color, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ strength: Double) {
      c.fill(
        canvas,
        with: .radialGradient(
          Gradient(stops: [
            .init(color: color.opacity(strength), location: 0),
            .init(color: color.opacity(strength * 0.52), location: 0.46),
            .init(color: color.opacity(0), location: 1),
          ]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
    }
    bloom(pool, 70, 635, 555, 0.82)
    bloom(glow, 350, 124 + bend, 460, 0.95)
    bloom(glow, 970, -30, 368, 0.48)
    bloom(pool, 880, 660, 380, 0.41)
    bloom(light, 337 + bend * 0.6, 236, 265, 0.99)
    bloom(light, 552, 47, 237, 0.28)
    let upperLight = GraphicsContext.Shading.linearGradient(
      Gradient(colors: [
        light.opacity(0), light, .white.opacity(0.94), light.opacity(0.32), light.opacity(0),
      ]),
      startPoint: CGPoint(x: 15, y: 365), endPoint: CGPoint(x: 859, y: 20))
    for i in [0, 1, 2] {
      let d = CGFloat(i)
      var path = Path()
      path.move(to: CGPoint(x: -60, y: 412 - 87 * d))
      path.addCurve(
        to: CGPoint(x: 444, y: 126 + bend + 16 * d),
        control1: CGPoint(x: 205, y: 504 - 25 * d),
        control2: CGPoint(x: 249, y: 232 + bend + 28 * d))
      path.addCurve(
        to: CGPoint(x: 1010, y: -56 - 78 * d),
        control1: CGPoint(x: 625, y: 29 + bend - 3 * d),
        control2: CGPoint(x: 740, y: 150 + 21 * d))
      if i == 0 {
        var veil = path
        veil.addLine(to: CGPoint(x: 1010, y: 660))
        veil.addLine(to: CGPoint(x: -60, y: 660))
        veil.closeSubpath()
        c.fill(
          veil,
          with: .linearGradient(
            Gradient(colors: [
              light.opacity(0.32), glow.opacity(0.12), pool.opacity(0.05),
            ]), startPoint: CGPoint(x: 355, y: 160), endPoint: CGPoint(x: 500, y: 373)))
      }
      c.opacity = i == 0 ? 0.74 : 0.32
      c.stroke(path, with: upperLight, lineWidth: i == 0 ? 1.35 : 0.8)
      c.opacity = 1
    }
    // A lower, cooler curve leaves the text column and the controls quiet.
    for i in 0...2 {
      let d = CGFloat(i)
      var arc = Path()
      arc.move(to: CGPoint(x: -10, y: 520 + d * 36))
      arc.addCurve(
        to: CGPoint(x: 1010, y: 469 + d * 57),
        control1: CGPoint(x: 380 + bend, y: 240 + 68 * d),
        control2: CGPoint(x: 505, y: 779 - 18 * d))
      let lowerLight = GraphicsContext.Shading.linearGradient(
        Gradient(colors: [
          pool.opacity(0.03), .white.opacity(0.44), light.opacity(0.7), glow.opacity(0.2),
          light.opacity(0.56),
        ]), startPoint: .zero, endPoint: CGPoint(x: 954, y: 0))
      if i == 0 {
        var shadow = arc
        shadow.addLine(to: CGPoint(x: 1010, y: 700))
        shadow.addLine(to: CGPoint(x: -10, y: 700))
        shadow.closeSubpath()
        c.fill(
          shadow,
          with: .linearGradient(
            Gradient(colors: [pool.opacity(0.46), sky.opacity(0.75)]),
            startPoint: CGPoint(x: 220, y: 412), endPoint: CGPoint(x: 280, y: 633)))
      }
      c.opacity = i == 0 ? 0.78 : 0.39
      c.stroke(arc, with: lowerLight, lineWidth: i == 0 ? 1 : 0.6)
      c.opacity = 1
    }
    bloom(glow, 506, 642, 255, 0.48)
    if quiet {
      c.fill(canvas, with: .color(sky.opacity(0.48)))
    } else {
      for (x, y, radius) in [(240.0, 158.0, 4.0), (506, 106, 3), (544, 374, 5), (285, 434, 3)] {
        let p = CGPoint(x: x, y: y + bend * 0.25)
        var star = Path()
        star.move(to: CGPoint(x: p.x, y: p.y - radius * 1.4))
        for (dx, dy) in [(1.0, 0.0), (0, 1.4), (-1, 0), (0, -1.4)] {
          star.addQuadCurve(to: CGPoint(x: p.x + radius * dx, y: p.y + radius * dy), control: p)
        }
        c.fill(star, with: .color(Studio.frost.opacity(0.85)))
      }
    }
  }
}
