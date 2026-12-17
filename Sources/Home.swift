import SwiftUI

struct Home: View {
  @ObservedObject var model: SnowHome
  @Namespace private var navigation
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var notice = ""
  @State private var noticeID = UUID()

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      ZStack {
        Group {
          switch model.page {
          case .snow: SnowControls(model: model)
          case .send: SnowMail(model: model)
          case .friends: FriendRoom(model: model)
          case .pets: MapleRoom(model: model)
          case .history: SnowInbox(model: model)
          case .settings: StudioSettings(model: model)
          }
        }
        .id(model.page)
        .transition(
          reduced
            ? .identity
            : .asymmetric(insertion: .opacity.combined(with: .offset(y: 10)), removal: .opacity))
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .animation(reduced ? nil : Studio.curve, value: model.page)
      .overlay(alignment: .topTrailing) { connection.padding(.top, 21).padding(.trailing, 24) }
      .overlay(alignment: .topLeading) {
        if !notice.isEmpty {
          Button {
            notice = ""
          } label: {
            HStack(spacing: 9) {
              Image(systemName: "info.circle.fill").foregroundStyle(Studio.ice)
              Text(verbatim: notice).font(.system(size: 13, weight: .medium)).lineLimit(2)
              Image(systemName: "xmark").font(.caption).foregroundStyle(Studio.muted)
            }.padding(.horizontal, 15).padding(.vertical, 9).background(
              Studio.plum, in: Capsule()
            ).frost(25)
          }.buttonStyle(SnowPress()).frame(maxWidth: 480, alignment: .leading)
            .padding(.leading, 27).padding(.top, 18).transition(.opacity)
        }
      }
    }
    .frame(width: Studio.size.width, height: Studio.size.height)
    .background {
      StudioBackdrop(page: model.page).equatable()
    }
    .foregroundStyle(.white).font(.system(size: 14, weight: .medium))
    .tint(Studio.ice).buttonStyle(SnowPress()).toggleStyle(IceToggle())
    .snowFocusStyle()
    .environment(\.colorScheme, .dark).ignoresSafeArea()
    .onChange(of: model.status) { value in
      withAnimation(reduced ? nil : .easeOut(duration: 0.17)) { notice = value }
      noticeID = UUID()
    }
    .onChange(of: model.page) { page in
      notice = ""
      if page == .history { model.unread = 0 }
    }
    .task(id: noticeID) {
      guard !notice.isEmpty else { return }
      try? await Task.sleep(nanoseconds: 4_600_000_000)
      if !Task.isCancelled {
        withAnimation(reduced ? nil : .easeOut(duration: 0.15)) { notice = "" }
      }
    }
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 9) {
        Studio.art("SendSnow", 38)
        Text("SendSnow").font(.system(size: 21, weight: .bold, design: .rounded)).tracking(-0.75)
      }.padding(.leading, 8).padding(.top, 53).padding(.bottom, 22)
      ForEach(SnowPage.allCases, id: \.self) { page in
        if page == .settings { Spacer() }
        navigationRow(page)
      }
    }
    .padding(.horizontal, 13).padding(.bottom, 23).frame(width: 194)
    .background(
      LinearGradient(
        colors: [
          Studio.plum.opacity(0.33), Studio.plum.opacity(0.69),
        ], startPoint: .top, endPoint: .bottom)
    )
    .overlay(alignment: .trailing) {
      LinearGradient(
        colors: [.clear, .white.opacity(0.2), .clear], startPoint: .top, endPoint: .bottom
      ).frame(width: 1)
    }
  }

  private func navigationRow(_ page: SnowPage) -> some View {
    let count = page == .friends ? model.requests.count : (page == .history ? model.unread : 0)
    return Button {
      if page == .history { model.unread = 0 }
      withAnimation(reduced ? nil : Studio.curve) { model.page = page }
    } label: {
      HStack(spacing: 11) {
        Studio.art(page.artwork, 29).hueRotation(.degrees(page == .settings ? 132 : 0)).shadow(
          color: .black.opacity(0.2), radius: 3, y: 2)
        Text(page.rawValue).font(
          .system(size: 14, weight: model.page == page ? .semibold : .medium))
        Spacer(minLength: 0)
        if count > 0 {
          Text("\(count)").font(.system(size: 11, weight: .bold)).padding(5).background(
            Studio.berry, in: Circle())
            .accessibilityHidden(true)
        }
      }.padding(.horizontal, 13).frame(height: 48)
        .background {
          if model.page == page {
            Color.clear.frost(14, active: true).matchedGeometryEffect(id: "focus", in: navigation)
          }
        }
    }.buttonStyle(SnowPress()).accessibilityAddTraits(model.page == page ? .isSelected : [])
      .accessibilityValue(count == 0 ? "" : (page == .history ? "\(count) unread" : "\(count) pending"))
  }

  private var connection: some View {
    let status = model.manuallyOffline ? "Offline" : (model.connected ? "Online" : "Connecting…")
    return HStack(spacing: 0) {
      HStack(spacing: 6) {
        Circle().fill(
          model.connected ? .mint : (model.manuallyOffline ? .white.opacity(0.55) : .orange)
        ).frame(width: 7, height: 7).accessibilityHidden(true)
        Text(status)
      }.padding(.leading, 11).padding(.trailing, 9)
      Divider().frame(height: 12).accessibilityHidden(true)
      Button(action: model.manuallyOffline ? model.discover : model.disconnect) {
        Text(model.manuallyOffline ? "Go online" : "Go offline")
          .fontWeight(.semibold).foregroundStyle(Studio.frost)
          .padding(.leading, 9).padding(.trailing, 11).frame(height: 29)
      }
      .help(model.manuallyOffline
        ? "Go online to receive the snowballs you missed."
        : "Go offline to pause live snowballs. Your notes will be waiting when you come back.")
    }
    .font(.system(size: 12, weight: .medium)).frame(height: 29).frost(16)
  }
}

struct SnowControls: View {
  @ObservedObject var model: SnowHome
  @Environment(\.accessibilityReduceMotion) var reduced
  @State private var shaking = false
  private var canScoop: Bool {
    !model.paused && model.overApps && model.piles && model.flags["directScoop"] == true
  }
  private var scoopHint: String {
    if model.paused { return "Resume snow to start making snowballs." }
    if !model.overApps || !model.piles {
      return "Turn on snowdrifts to gather snow from window edges."
    }
    if model.flags["directScoop"] != true { return "Turn on scooping to grab the snow." }
    return "Grab a drift and roll along the edge. Flick up to throw, or aim at Send snowball to send it with a note."
  }
  var body: some View {
    Stage {
      Button {
        guard !shaking else { return }
        if !reduced {
          withAnimation(.easeOut(duration: 0.11)) { shaking = true }
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) {
            withAnimation(.interpolatingSpring(stiffness: 220, damping: 10)) { shaking = false }
          }
        }
        if model.piles && model.overApps && !model.paused { model.wind() }
      } label: {
        ZStack {
          Sculpture(name: "Globe", size: 315)
          Canvas { c, s in
            for i in 0..<(model.paused ? 0 : model.intensityPercent / 2) {
              let x = CGFloat((i * 137 + 62) % 281)
              let y = CGFloat((i * 67 + 25) % 237)
              let d = CGFloat(2 + i % 3)
              c.fill(
                Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                with: .color(.white.opacity(i % 2 == 0 ? 0.6 : 0.95)))
            }
          }.frame(width: 268, height: 257).clipShape(Circle()).offset(y: -23).allowsHitTesting(
            false)
        }.rotationEffect(.degrees(shaking ? -8 : 0), anchor: .bottom)
          .saturation(model.paused ? 0.35 : 1).opacity(model.paused ? 0.75 : 1)
          .animation(reduced ? nil : Studio.curve, value: model.paused)
      }.help("Shake the snow globe").accessibilityLabel("Shake the snow globe")
    } form: {
      VStack(alignment: .leading, spacing: 22) {
        PageTitle(
          "Snowfall",
          model.paused
            ? "Snow is paused on all displays."
            : (model.overApps ? "A little winter on your Mac." : "Snow falls behind your windows."))
        if model.cityOverride {
          SecondaryAction("Using \(model.currentCity) weather", "cloud.snow.fill") {
            model.page = .settings
          }
        } else {
          VStack(spacing: 10) {
            HStack {
              Text("Intensity")
              Spacer()
              Text("\(model.intensityPercent)%").monospacedDigit().foregroundStyle(Studio.frost)
            }
            SnowSlider(value: $model.intensityPercent)
          }
        }
        VStack(spacing: 6) {
          Toggle(isOn: $model.overApps) {
            Label("Snow over apps", systemImage: "macwindow.on.rectangle")
          }
          Divider()
          Toggle(isOn: $model.piles) { Label("Snowdrifts", systemImage: "mountain.2.fill") }
            .disabled(!model.overApps)
        }.padding(.horizontal, 16).padding(.vertical, 10).frost()
        VStack(alignment: .leading, spacing: 9) {
          Label("Make a snowball", systemImage: "hand.draw.fill")
            .font(.system(size: 13, weight: .semibold))
          Text(scoopHint).font(.system(size: 13)).foregroundStyle(Studio.muted)
            .fixedSize(horizontal: false, vertical: true)
          if !canScoop {
            SecondaryAction("Enable snowball play", "snowflake", action: model.prepareScoop)
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    } actions: {
      SkyButton(
        model.paused ? "Resume snow" : "Pause snow", model.paused ? "play.fill" : "pause.fill"
      ) { model.paused.toggle() }
    }
  }
}
