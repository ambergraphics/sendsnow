import SwiftUI

struct StudioSettings: View {
  @ObservedObject var model: SnowHome
  @State private var section = "Desktop"
  @State private var city = ""
  @State private var wallpaper = 0
  @Environment(\.accessibilityReduceMotion) var reduced
  private let sections = ["Desktop", "Motion", "Weather", "Wallpapers", "About"]
  private static let previews: [NSImage] = {
    let themes = WinterWallpapers()
    return (0...2).map { i in
      themes.render(i, width: 400, height: 250).flatMap { NSImage(data: $0) } ?? NSImage()
    }
  }()
  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      Text("Settings").font(.system(size: 34, weight: .semibold, design: .rounded))
      HStack(spacing: 3) {
        ForEach(sections, id: \.self) { title in
          Button {
            section = title
          } label: {
            Text(title).frame(maxWidth: .infinity).frame(height: 34)
              .background(.white.opacity(section == title ? 0.2 : 0), in: Capsule())
          }.accessibilityAddTraits(section == title ? .isSelected : [])
        }
      }.padding(4).frost(22)
      Group {
        switch section {
        case "Motion": motion
        case "Weather": weather
        case "Wallpapers": themes
        case "About": StudioAbout(model: model)
        default: desktop
        }
      }.frame(maxWidth: .infinity, alignment: .leading).animation(
        reduced ? nil : Studio.curve, value: section)
      Spacer(minLength: 0)
    }.padding(.top, 74).padding(.horizontal, 64).padding(.bottom, 30)
  }

  private func option(_ title: String, _ symbol: String, _ key: String) -> some View {
    Toggle(isOn: Binding(get: { model.flags[key] ?? false }, set: { model.setFlag(key, $0) })) {
      Label(title, systemImage: symbol)
    }
  }
  private var desktop: some View {
    VStack(alignment: .leading, spacing: 17) {
      VStack(spacing: 8) {
        Toggle(isOn: $model.economy) { Label("Use less power", systemImage: "leaf.fill") }
        Text("Reduces the animation frame rate and the number of falling flakes.")
          .font(.system(size: 13)).foregroundStyle(Studio.muted).frame(
            maxWidth: .infinity, alignment: .leading)
        Divider()
        option("Quick controls at the MacBook notch", "menubar.rectangle", "notch")
        Divider()
        option("Scoop snow from window edges", "hand.draw.fill", "directScoop")
        option("Show a snowball in the corner", "circle.fill", "corner")
        option("Christmas tree", "tree.fill", "tree")
      }.padding(18).frost(19)
      HStack {
        SecondaryAction("Build a snowman", "snowflake", action: model.buildMan)
        SecondaryAction("Clear snow", "wind", action: model.clear)
      }
      Text(
        "Click a drift to stack a snowman. To throw, drag along the snow, flick up and release."
      )
      .font(.system(size: 13)).foregroundStyle(Studio.muted).lineSpacing(2).fixedSize(
        horizontal: false, vertical: true)
    }
  }
  private var motion: some View {
    VStack(alignment: .leading, spacing: 22) {
      VStack(spacing: 10) {
        option("MacBook tilt and lid", "laptopcomputer", "motion")
        Divider()
        option("Invert tilt", "arrow.left.and.right", "invert")
        option("Respond to bumps", "waveform.path.ecg", "bumps")
      }.padding(18).frost(19)
      Text(
        reduced
          ? "Reduce Motion is on. Tilt, bumps and wind are paused."
          : "Tilt your MacBook to watch loose snow slip into little mounds. Motion uses the built-in display and requires compatible sensors."
      )
      .font(.system(size: 14)).foregroundStyle(Studio.muted).lineSpacing(3)
      SecondaryAction("Gust of wind", "wind", action: model.wind).disabled(reduced)
    }
  }
  private var weather: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 15) {
        Studio.art("Frostman", 62)
        VStack(alignment: .leading, spacing: 4) {
          Text(model.currentCity.isEmpty ? "Match a city’s weather" : model.currentCity).font(
            .title2
          ).lineLimit(1)
          Text(model.cityStatus).foregroundStyle(Studio.muted)
        }
      }
      HStack {
        TextField("City name", text: $city).textFieldStyle(.plain)
          .padding(14).frost()
        SecondaryAction("Sync weather", "cloud.snow.fill") { model.city(city) }
          .disabled(city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if !model.currentCity.isEmpty { Button("Turn off") { model.city("") } }
      }
      Text(
        "Open-Meteo receives the city and its coordinates for updates every 30 minutes until you quit. When there’s no snow in the city, snowfall stops on your Mac."
      )
      .font(.system(size: 14)).foregroundStyle(Studio.muted).lineSpacing(3)
      Link("Weather by Open-Meteo ↗", destination: URL(string: "https://open-meteo.com/")!)
    }
  }
  private var themes: some View {
    VStack(alignment: .leading, spacing: 22) {
      HStack(spacing: 12) {
        ForEach(0..<3, id: \.self) { index in
          Button {
            wallpaper = index
          } label: {
            VStack(spacing: 12) {
              Image(nsImage: Self.previews[index]).resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 13))
                .overlay {
                  RoundedRectangle(cornerRadius: 13).strokeBorder(
                    wallpaper == index ? Studio.ice : .white.opacity(0.3), lineWidth: 2)
                }
              Text(["Rose Peaks", "Twilight Forest", "Northern Lights"][index])
            }
          }.accessibilityAddTraits(index == wallpaper ? .isSelected : [])
        }
      }
      HStack {
        SecondaryAction("Set wallpaper", "photo") { model.wallpaper(wallpaper) }
        SecondaryAction("Restore previous", "arrow.uturn.backward") { model.wallpaper(-1) }
      }
      Text("Changes the display under your pointer.").foregroundStyle(Studio.muted)
    }
  }
}
