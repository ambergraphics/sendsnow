import SwiftUI

enum Studio {
  static let size = CGSize(width: 944, height: 608)
  static let plum = Color(red: 0.145, green: 0.088, blue: 0.165)
  static let berry = Color(red: 0.94, green: 0.25, blue: 0.31)
  static let frost = Color(red: 1, green: 0.91, blue: 0.8)
  static let ice = Color(red: 1, green: 0.75, blue: 0.54)
  static let muted = Color.white.opacity(0.84)
  static let violet = Color(red: 0.69, green: 0.28, blue: 0.4)
  static let curve = Animation.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.26)
  // Loaded on demand, shared between scenes, including during slider drags.
  private static var images = [String: NSImage]()
  static func image(_ name: String) -> Image {
    if let image = images[name] { return Image(nsImage: image).resizable() }
    let ext = name == "SendSnow" ? "icns" : "png"
    if let url = Bundle.main.url(forResource: name, withExtension: ext),
      let image = NSImage(contentsOf: url)
    {
      images[name] = image
      return Image(nsImage: image).resizable()
    }
    return Image(systemName: "snowflake").resizable()
  }
  static func art(_ name: String, _ size: CGFloat) -> some View {
    image(name).scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
  }
}

struct Frost: ViewModifier {
  var radius: CGFloat
  var active: Bool
  @Environment(\.accessibilityReduceTransparency) private var solid
  func body(content: Content) -> some View {
    let edge = RoundedRectangle(cornerRadius: radius, style: .continuous)
    content.background {
      edge.fill(Studio.plum.opacity(solid ? 1 : 0.38))
      edge.fill(
        LinearGradient(
          colors: [.white.opacity(active ? 0.24 : 0.1), .white.opacity(active ? 0.11 : 0.045)],
          startPoint: .topLeading, endPoint: .bottomTrailing))
      edge.strokeBorder(
        LinearGradient(
          colors: [.white.opacity(active ? 0.46 : 0.21), .white.opacity(0.055)],
          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
    }
  }
}

extension View {
  func frost(_ radius: CGFloat = 15, active: Bool = false) -> some View {
    modifier(Frost(radius: radius, active: active))
  }

  // Keep the controls in the keyboard focus chain without the rectangular system halo.
  @ViewBuilder func snowFocusStyle() -> some View {
    if #available(macOS 14, *) {
      focusEffectDisabled()
    } else {
      self
    }
  }

  func snowControlFocus() -> some View {
    modifier(SnowControlFocus())
  }
}

private struct SnowControlFocus: ViewModifier {
  @Environment(\.isFocused) private var focused
  func body(content: Content) -> some View {
    // macOS 13 uses the focus shape. The pointer hit area stays unchanged.
    content.contentShape(.focusEffect, Path())
      .shadow(color: focused && NSApp.isFullKeyboardAccessEnabled ? Studio.ice : .clear, radius: 5)
  }
}

struct SnowPress: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduced
  @Environment(\.isEnabled) var enabled
  func makeBody(configuration: Configuration) -> some View {
    HoverBody(content: configuration.label, pressed: configuration.isPressed, reduced: reduced)
      .opacity(enabled ? 1 : 0.48)
  }
  struct HoverBody<Content: View>: View {
    let content: Content
    let pressed: Bool
    let reduced: Bool
    @State var hovered = false
    var body: some View {
      content.contentShape(Rectangle()).snowControlFocus().brightness(hovered ? 0.09 : 0)
        .scaleEffect(pressed && !reduced ? 0.96 : 1)
        .onHover { hovered = $0 }
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: pressed)
        .animation(reduced ? nil : .easeOut(duration: 0.13), value: hovered)
    }
  }
}

struct SkyButton: View {
  let label: String
  var icon: String
  var success: Bool
  let action: () -> Void
  @Environment(\.accessibilityReduceMotion) var reduced
  init(_ label: String, _ icon: String, success: Bool = false, action: @escaping () -> Void) {
    self.label = label
    self.icon = icon
    self.success = success
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      HStack(spacing: 10) {
        Image(systemName: icon).font(.system(size: 16, weight: .semibold))
        Text(verbatim: label).font(.system(size: 17, weight: .semibold, design: .rounded))
          .lineLimit(1).minimumScaleFactor(0.8)
      }
      .padding(.horizontal, 27).frame(minWidth: 176, maxWidth: 260).fixedSize(
        horizontal: true, vertical: false
      ).frame(height: 54)
      .background {
        let stops: [Color] =
          success
          ? [.mint, Color(red: 0, green: 0.59, blue: 0.57)]
          : [
            Color(red: 1, green: 0.47, blue: 0.29), Studio.berry,
            Color(red: 0.78, green: 0.08, blue: 0.23),
          ]
        Capsule().fill(
          LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing))
        Capsule().fill(
          LinearGradient(
            colors: [.white.opacity(0.28), .clear, .black.opacity(0.12)], startPoint: .top,
            endPoint: .bottom))
        Capsule().strokeBorder(
          LinearGradient(
            colors: [.white.opacity(0.88), .white.opacity(0.34), .white.opacity(0.6)],
            startPoint: .top, endPoint: .bottom), lineWidth: 1.35)
      }
      .foregroundColor(.white)
      .shadow(color: (success ? Color.mint : Studio.berry).opacity(0.35), radius: 18, y: 3)
      .shadow(color: Color.black.opacity(0.23), radius: 6, y: 4)
    }
    .buttonStyle(SnowPress())
    .animation(reduced ? nil : Studio.curve, value: label)
  }
}

struct SecondaryAction: View {
  let title: String
  let icon: String
  let action: () -> Void
  init(_ title: String, _ icon: String, action: @escaping () -> Void) {
    self.title = title
    self.icon = icon
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Label(title, systemImage: icon)
        .font(.system(size: 13, weight: .semibold)).padding(.horizontal, 15)
        .frame(height: 35).frost(18, active: true)
    }.buttonStyle(SnowPress())
  }
}

struct IceToggle: ToggleStyle {
  @Environment(\.accessibilityReduceMotion) var reduced
  func makeBody(configuration: Configuration) -> some View {
    Button {
      configuration.isOn.toggle()
    } label: {
      HStack(spacing: 10) {
        configuration.label
        Spacer(minLength: 5)
        Capsule().fill(
          configuration.isOn ? Studio.berry : .white.opacity(0.22)
        )
        .frame(width: 38, height: 22)
        .overlay { Capsule().strokeBorder(.white.opacity(0.2)) }
        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
          Circle().fill(.white.gradient).frame(width: 18, height: 18).shadow(
            color: .black.opacity(0.22), radius: 2, y: 1
          ).padding(2)
        }.animation(reduced ? nil : Studio.curve, value: configuration.isOn)
      }.frame(minHeight: 33)
    }.buttonStyle(SnowPress()).accessibilityValue(configuration.isOn ? "On" : "Off")
  }
}

struct PageTitle: View {
  let title: String
  let detail: String
  init(_ title: String, _ detail: String) {
    self.title = title
    self.detail = detail
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      Text(verbatim: title).font(.system(size: 36, weight: .semibold, design: .rounded)).tracking(
        -1.1
      ).lineLimit(1).minimumScaleFactor(0.75)
      Text(verbatim: detail).font(.system(size: 15)).lineSpacing(3).foregroundStyle(Studio.muted)
        .fixedSize(horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct Stage<Picture: View, Form: View, Actions: View>: View {
  @ViewBuilder var picture: () -> Picture
  @ViewBuilder var form: () -> Form
  @ViewBuilder var actions: () -> Actions
  var body: some View {
    ZStack(alignment: .bottom) {
      HStack(spacing: 30) {
        picture().frame(width: 322, height: 395)
        form().frame(width: 320)
      }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 64)
      actions().frame(height: 56).padding(.bottom, 52)
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct Sculpture: View {
  var name: String
  var size: CGFloat = 285
  var body: some View {
    Studio.art(name, size).shadow(color: .black.opacity(0.22), radius: 13, y: 14)
  }
}
