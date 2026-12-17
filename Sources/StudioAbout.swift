import SwiftUI

struct AppBuildInfo {
  let version: String?
  let build: String?
  let builtAt: Date?

  init(info: [String: Any]? = Bundle.main.infoDictionary) {
    version = info?["CFBundleShortVersionString"] as? String
    build = info?["CFBundleVersion"] as? String
    builtAt = info?["SendSnowBuiltAt"] as? Date
  }
}

struct StudioAbout: View {
  @ObservedObject var model: SnowHome
  var build = AppBuildInfo()

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 11) {
          Studio.art("SendSnow", 42).accessibilityHidden(true)
          Text("SendSnow").font(.system(size: 20, weight: .semibold, design: .rounded))
        }
        Divider()
        HStack(alignment: .top, spacing: 32) {
          buildDetail("Version") { Text(verbatim: build.version ?? "Unavailable") }
          buildDetail("Build") { Text(verbatim: build.build ?? "Unavailable") }
          buildDetail("Built") {
            if let date = build.builtAt {
              Text(date, format: .dateTime.day().month(.abbreviated).year().hour().minute())
            } else {
              Text("Unavailable")
            }
          }
          Spacer(minLength: 0)
        }
      }
      .padding(18).frame(maxWidth: .infinity, alignment: .leading).frost(19)

      DisplayNameField(name: $model.name)
      SecondaryAction("Open Friends", "person.2") { model.page = .friends }
    }
  }

  private func buildDetail<Value: View>(_ label: String, @ViewBuilder value: () -> Value)
    -> some View
  {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.system(size: 12)).foregroundStyle(Studio.muted)
      value().font(.system(size: 14, weight: .semibold)).monospacedDigit()
        .textSelection(.enabled)
    }
  }
}
