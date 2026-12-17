import SwiftUI

/// The status-item surface shares the same bindings as the dashboard.
struct QuickSnow: View {
  static let size = CGSize(width: 320, height: 500)
  @ObservedObject var model: SnowHome
  let open: (SnowPage) -> Void
  let clear: () -> Void
  let quit: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var cleared = false
  @State private var clearID = 0

  init(
    model: SnowHome, open: @escaping (SnowPage) -> Void,
    clear: @escaping () -> Void, quit: @escaping () -> Void
  ) {
    self.model = model
    self.open = open
    self.clear = clear
    self.quit = quit
  }

  private var motion: Animation? { reduced ? nil : .easeOut(duration: 0.22) }
  private var invitations: Int { model.requests.count }
  private var online: Int { model.friends.filter(\.online).count }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 8) {
        Button {
          open(.snow)
        } label: {
          HStack(spacing: 8) {
            QuickIcon("SendSnow", fallback: "snowflake", size: 28)
            Text("SendSnow").font(.system(size: 16, weight: .bold, design: .rounded))
          }.frame(height: 34)
        }
        .buttonStyle(QuickPress())
        .accessibilityLabel("Open SendSnow")
        .help("Open SendSnow")
        Spacer()
        Button {
          open(.pets)
        } label: {
          QuickIcon("Maple", fallback: "pawprint.fill", size: 31).frame(width: 34, height: 34)
        }
        .buttonStyle(QuickPress())
        .accessibilityLabel("Visit Maple")
        .help("Visit Maple")
        Button {
          open(.settings)
        } label: {
          QuickIcon("Gear", fallback: "gearshape.fill", size: 24).hueRotation(.degrees(132)).frame(
            width: 34, height: 34)
        }
        .buttonStyle(QuickPress())
        .accessibilityLabel("Settings")
        .help("Settings")
      }
      .frame(height: 38)
      controls.frame(height: 124)
      if model.cityOverride {
        Button {
          open(.settings)
        } label: {
          HStack(spacing: 8) {
            Image(systemName: "cloud.snow.fill").symbolRenderingMode(.multicolor)
            Text("Synced with city weather")
            Image(systemName: "chevron.right").font(.caption)
          }
          .font(.system(size: 13, weight: .semibold, design: .rounded))
          .frame(maxWidth: .infinity).frame(height: 40)
          .background(.black.opacity(0.24), in: Capsule())
          .overlay { Capsule().strokeBorder(.white.opacity(0.12)) }
        }
        .buttonStyle(QuickPress())
        .help("Manage city weather")
        .frame(height: 54)
      } else {
        intensity
      }
      VStack(spacing: 0) {
        quickToggle("Snow over apps", "macwindow", $model.overApps)
        quickToggle("Snowdrifts", "mountain.2.fill", $model.piles).disabled(!model.overApps)
          .opacity(model.overApps ? 1 : 0.5)
      }
      .padding(.top, 14)
      shortcuts.padding(.top, 16)
      Spacer(minLength: 0)
      footer
    }
    .padding(.horizontal, 18)
    .padding(.top, 14)
    .padding(.bottom, 10)
    .frame(width: Self.size.width, height: Self.size.height)
    .foregroundStyle(.white)
    .font(.system(size: 14, weight: .medium, design: .rounded))
    .background { QuickDusk(paused: model.paused) }
    .animation(motion, value: model.paused)
    .snowFocusStyle()
    .environment(\.colorScheme, .dark)
    .task(id: clearID) {
      guard cleared else { return }
      try? await Task.sleep(nanoseconds: 1_500_000_000)
      if !Task.isCancelled { cleared = false }
    }
    .onDisappear { cleared = false }
  }

  private var controls: some View {
    HStack(spacing: 0) {
      ZStack {
        Canvas { context, size in
          // Deterministic crystal flecks. No perpetual animation under the menu bar.
          for i in 0..<(model.paused ? 6 : 10 + model.intensityPercent / 3) {
            let r = CGFloat(i % 4) * 0.5 + 0.5
            let x = size.width * CGFloat((47 * i + 7) % 97) / 97
            let y = size.height * CGFloat((39 * i + 12) % 89) / 89
            let dot = CGRect(x: x, y: y, width: 2 * r, height: 2 * r)
            context.fill(
              Path(ellipseIn: dot), with: .color(.white.opacity(i % 3 == 0 ? 0.75 : 0.4)))
          }
        }
        .frame(width: 131, height: 108)
        QuickIcon("Frostman", fallback: "snowflake", size: 109)
          .shadow(color: Studio.ice.opacity(0.37), radius: 16)
          .shadow(color: .black.opacity(0.18), radius: 4, y: 6)
          .rotationEffect(
            .degrees(reduced ? 0 : (model.paused ? -20 : Double(model.intensityPercent - 50) * 0.3))
          )
          .scaleEffect(model.paused && !reduced ? 0.88 : 1)
          .saturation(model.paused ? 0.4 : 1)
          .opacity(model.paused ? 0.65 : 1)
      }
      .frame(width: 136)
      .accessibilityHidden(true)
      Spacer(minLength: 0)
      VStack(spacing: 12) {
        Text(model.paused ? "Paused" : "Snowfall")
          .font(.system(size: 27, weight: .semibold, design: .rounded))
          .accessibilityLabel(model.paused ? "Snow paused" : "Snow enabled")
        Button {
          model.paused.toggle()
        } label: {
          HStack(spacing: 7) {
            Image(systemName: model.paused ? "play.fill" : "pause.fill")
              .font(.system(size: 11, weight: .bold))
            Text(model.paused ? "Resume" : "Pause")
          }
          .font(.system(size: 14, weight: .bold, design: .rounded))
          .foregroundStyle(Studio.plum)
          .frame(width: 125, height: 37)
          .background(
            LinearGradient(
              colors: [.white, Studio.ice],
              startPoint: .top, endPoint: .bottom), in: Capsule()
          )
          .overlay { Capsule().strokeBorder(.white.opacity(0.7)) }
          .shadow(color: Studio.berry.opacity(0.39), radius: 10, y: 4)
        }
        .buttonStyle(QuickPress())
      }
      .frame(width: 144)
    }
  }

  private var intensity: some View {
    VStack(spacing: 4) {
      HStack {
        Text("Intensity")
        Spacer()
        Text("\(model.intensityPercent)%").monospacedDigit().foregroundStyle(.white.opacity(0.85))
      }
      .padding(.horizontal, 4)
      .frame(height: 22)
      SnowSlider(value: $model.intensityPercent)
    }
  }

  private func quickToggle(_ title: String, _ symbol: String, _ binding: Binding<Bool>) -> some View
  {
    Toggle(isOn: binding) {
      HStack(spacing: 10) {
        Image(systemName: symbol).frame(width: 19).foregroundStyle(.white.opacity(0.8))
        Text(title)
      }
    }
    .toggleStyle(QuickSwitch())
    .padding(.horizontal, 4).frame(height: 40)
  }

  private var shortcuts: some View {
    VStack(spacing: 0) {
      shortcut("Send a snowball", art: "Love", fallback: "paperplane.fill", page: .send)
      Rectangle().fill(.white.opacity(0.1)).frame(height: 1).padding(.leading, 54)
      shortcut("Friends", art: "Pair", fallback: "person.2.fill", page: .friends)
    }
    .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 19))
    .overlay { RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.11)) }
  }

  private func shortcut(_ label: String, art: String, fallback: String, page: SnowPage) -> some View
  {
    Button {
      open(page)
    } label: {
      HStack(spacing: 10) {
        QuickIcon(art, fallback: fallback, size: 29)
        Text(label)
        Spacer(minLength: 0)
        if page == .friends {
          if invitations > 0 {
            Text("\(invitations) new").font(.system(size: 11, weight: .bold, design: .rounded))
              .padding(.horizontal, 8).padding(.vertical, 3).background(Studio.berry, in: Capsule())
          } else if online > 0 {
            Circle().fill(.mint).frame(width: 6, height: 6)
            Text("\(online) online").font(.system(size: 12, design: .rounded))
          }
        }
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.white.opacity(0.55))
      }
      .padding(.horizontal, 15).frame(height: 52)
    }
    .buttonStyle(QuickPress())
  }

  private var footer: some View {
    HStack {
      Button {
        clear()
        cleared = true
        clearID += 1
      } label: {
        Label(cleared ? "Snow cleared" : "Clear snow", systemImage: cleared ? "checkmark" : "wind")
          .frame(height: 36).padding(.horizontal, 7)
      }
      .animation(motion, value: cleared)
      Spacer()
      Button(action: quit) {
        Label("Quit", systemImage: "power").frame(height: 36).padding(.horizontal, 7)
      }
      .help("Quit SendSnow")
    }
    .buttonStyle(QuickPress())
    .font(.system(size: 13, weight: .medium, design: .rounded))
    .foregroundStyle(.white.opacity(0.8))
  }
}

/// Static curves behind the snowman. Only the light changes when pausing.
private struct QuickDusk: View {
  let paused: Bool

  var body: some View {
    ZStack {
      LinearGradient(
        colors: [
          Color(red: 0.25, green: 0.12, blue: 0.24),
          Color(red: 0.16, green: 0.11, blue: 0.24),
          Studio.plum,
        ], startPoint: .topTrailing, endPoint: .bottomLeading)
      RadialGradient(
        colors: [
          Studio.ice, Color(red: 0.93, green: 0.36, blue: 0.31).opacity(0.85),
          Studio.violet.opacity(0.52), .clear,
        ],
        center: UnitPoint(x: 0.19, y: 0.24), startRadius: 0, endRadius: 185
      ).opacity(paused ? 0.28 : 0.92)
      RadialGradient(
        colors: [Studio.berry.opacity(0.32), .clear],
        center: UnitPoint(x: 1.08, y: 0.76), startRadius: 0, endRadius: 195
      ).opacity(paused ? 0.32 : 1)
      Canvas { context, size in
        let w = size.width
        let h = size.height
        let light = Gradient(colors: [
          Studio.frost.opacity(0.42), Studio.ice.opacity(0.74), Studio.berry.opacity(0.12),
          Studio.ice.opacity(0.4),
        ])
        for i in 0...2 {
          let d = CGFloat(i)
          var arc = Path()
          arc.move(to: CGPoint(x: -8, y: h * 0.32 - d * 17))
          arc.addCurve(
            to: CGPoint(x: w + 8, y: 46 + d * 6),
            control1: CGPoint(x: w * 0.43, y: 194 - d * 8),
            control2: CGPoint(x: w * 0.42, y: 6 + d * 13))
          let glow = GraphicsContext.Shading.linearGradient(
            light, startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
          if i == 1 {
            var halo = context
            halo.addFilter(.blur(radius: 9))
            halo.stroke(arc, with: glow, lineWidth: 13)
          }
          context.stroke(arc, with: glow, lineWidth: i == 1 ? 1.3 : 0.6)
        }
      }.opacity(paused ? 0.24 : 0.76)
    }.allowsHitTesting(false).accessibilityHidden(true)
  }
}

private struct QuickIcon: View {
  let asset: NSImage?
  let fallback: String
  let size: CGFloat

  init(_ name: String, fallback: String, size: CGFloat) {
    asset = NSImage(named: name)
    self.fallback = fallback
    self.size = size
  }

  var body: some View {
    Group {
      if let asset {
        Image(nsImage: asset).resizable()
      } else {
        Image(systemName: fallback).resizable()
      }
    }
    .scaledToFit().frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

private struct QuickPress: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduced

  func makeBody(configuration: Configuration) -> some View {
    BodyView(configuration: configuration, reduced: reduced)
  }

  private struct BodyView: View {
    let configuration: Configuration
    let reduced: Bool
    @State private var hovered = false

    var body: some View {
      configuration.label
        .background(RoundedRectangle(cornerRadius: 12).fill(.white.opacity(hovered ? 0.08 : 0)))
        .contentShape(Rectangle())
        .snowControlFocus()
        .scaleEffect(!reduced && configuration.isPressed ? 0.96 : 1)
        .opacity(configuration.isPressed ? 0.75 : 1)
        .animation(reduced ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
        .animation(reduced ? nil : .easeOut(duration: 0.17), value: hovered)
        .onHover { hovered = $0 }
    }
  }
}

private struct QuickSwitch: ToggleStyle {
  @Environment(\.accessibilityReduceMotion) private var reduced

  func makeBody(configuration: Configuration) -> some View {
    Button {
      configuration.isOn.toggle()
    } label: {
      HStack {
        configuration.label
        Spacer()
        Capsule()
          .fill(configuration.isOn ? Studio.berry : .white.opacity(0.2))
          .frame(width: 39, height: 23)
          .overlay { Capsule().strokeBorder(.white.opacity(0.17)) }
          .overlay(alignment: configuration.isOn ? .trailing : .leading) {
            Circle().fill(.white).frame(width: 19, height: 19)
              .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
              .padding(2)
          }
          .animation(reduced ? nil : .easeOut(duration: 0.18), value: configuration.isOn)
      }
      .frame(height: 36)
    }
    .buttonStyle(QuickPress())
    .accessibilityValue(configuration.isOn ? "On" : "Off")
  }
}
