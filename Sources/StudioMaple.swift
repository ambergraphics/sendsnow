import SwiftUI

struct MapleRoom: View {
  @ObservedObject var model: SnowHome

  private var careHint: String {
    guard let partner = model.partner else {
      if let friend = model.friends.first(where: { model.chosenBy.contains($0.id) }) {
        return
          "\(friend.name) wants to look after Maple with you. Choose their name above to share meals."
      }
      return "Choose each other here to share mealtimes when you’re both online."
    }
    if !partner.online || !model.connected {
      return "You can feed Maple here while you’re apart. Meals are shared when you’re both online."
    }
    if !model.sharingMaple {
      return "Ask \(partner.name) to choose you in Maple, too. Until then, meals stay on this Mac."
    }
    return "When either of you feeds Maple, she comes running on both Macs."
  }

  private var shareMenu: some View {
    HStack(spacing: 10) {
      Label("Share care", systemImage: "heart.fill")
      Spacer()
      if model.sharingMaple { Circle().fill(.mint).frame(width: 7, height: 7) }
      Menu {
        Button("Just me") { model.shareMaple(with: nil) }
        ForEach(model.friends) { person in
          Button(person.name + (model.chosenBy.contains(person.id) ? " · chose you" : "")) {
            model.shareMaple(with: person.id)
          }
        }
        Divider()
        Button("Add a friend…") { model.page = .friends }
      } label: {
        Text(verbatim: model.partner?.name ?? "Just me")
      }
      .menuStyle(.borderlessButton)
      .accessibilityLabel("Care for Maple with")
      .accessibilityValue(model.partner?.name ?? "Just me")
      .frame(maxWidth: 140)
    }.frame(height: 37)
  }

  var body: some View {
    Stage {
      ZStack {
        MapleSnowbank().frame(width: 304, height: 54).offset(y: 103)
        MapleView(play: model.playCount, meal: model.mealCount)
          .frame(width: 314, height: 300)
      }.accessibilityHidden(true)
    } form: {
      VStack(alignment: .leading, spacing: 20) {
        PageTitle("Maple", "A little ginger cat to look after together.")
        HStack(spacing: 10) {
          Studio.art("MapleBowl", 35)
          if let date = model.fedAt {
            VStack(alignment: .leading, spacing: 3) {
              Text(
                model.fedBy == nil
                  ? "You fed Maple" : "\(model.partner?.name ?? "Your partner") fed Maple"
              )
              .lineLimit(1)
              Text("\(date, style: .date) · \(date, style: .time)").font(.system(size: 12))
                .foregroundStyle(Studio.frost)
            }
          } else {
            Text("Is it time for a snack?").foregroundStyle(Studio.frost)
          }
        }.frame(height: 38)
        VStack(spacing: 6) {
          Toggle(isOn: Binding(get: { !model.pet.isEmpty }, set: { model.pet = $0 ? "Maple" : "" }))
          {
            Label("Show Maple on desktop", systemImage: "macwindow")
          }
          Divider()
          shareMenu
        }.padding(.horizontal, 16).padding(.vertical, 10).frost()
        if !model.pet.isEmpty && !model.paused {
          Text("Click Maple to feed, pet or play. Drag her to a new spot.")
            .font(.system(size: 13)).foregroundStyle(Studio.frost)
            .fixedSize(horizontal: false, vertical: true)
        }
        Text(verbatim: careHint).font(.system(size: 13)).lineSpacing(3)
          .foregroundStyle(Studio.muted).fixedSize(horizontal: false, vertical: true)
      }
    } actions: {
      HStack(spacing: 18) {
        Button(action: model.play) {
          HStack(spacing: 7) {
            Studio.art("MapleYarn", 23)
            Text("Play").font(.system(size: 15, weight: .semibold, design: .rounded))
          }.padding(.horizontal, 20).frame(height: 47).frost(24, active: true)
        }.help("Play with yarn").disabled(model.eating)
        SkyButton(
          model.eating ? "Yum!" : "Feed Maple", model.eating ? "heart.fill" : "fork.knife",
          action: model.feed
        )
        .allowsHitTesting(!model.eating)
      }
    }
  }
}

/// Maple's feet stay on the same line while the portrait pulls back for play.
private struct MapleSnowbank: View {
  var body: some View {
    Canvas { context, _ in
      var path = Path()
      path.move(to: CGPoint(x: 2, y: 29))
      path.addCurve(
        to: CGPoint(x: 62, y: 13), control1: CGPoint(x: 8, y: 16),
        control2: CGPoint(x: 47, y: 10))
      path.addCurve(
        to: CGPoint(x: 204, y: 7), control1: CGPoint(x: 100, y: 7),
        control2: CGPoint(x: 140, y: -3))
      path.addCurve(
        to: CGPoint(x: 302, y: 27), control1: CGPoint(x: 233, y: 10),
        control2: CGPoint(x: 295, y: 11))
      path.addCurve(
        to: CGPoint(x: 181, y: 43), control1: CGPoint(x: 296, y: 43),
        control2: CGPoint(x: 225, y: 39))
      path.addCurve(
        to: CGPoint(x: 2, y: 29), control1: CGPoint(x: 135, y: 49),
        control2: CGPoint(x: 20, y: 45))
      path.closeSubpath()
      var lower = context
      lower.translateBy(x: 0, y: 5)
      lower.fill(
        path,
        with: .linearGradient(
          Gradient(colors: [
            Color(red: 0.79, green: 0.64, blue: 0.82), Color(red: 0.49, green: 0.39, blue: 0.71),
          ]), startPoint: .zero, endPoint: CGPoint(x: 270, y: 44)))
      context.fill(
        path,
        with: .linearGradient(
          Gradient(colors: [
            Studio.frost, .white, Color(red: 0.82, green: 0.79, blue: 0.98),
          ]), startPoint: CGPoint(x: 140, y: 0), endPoint: CGPoint(x: 144, y: 48)))
      for (x, y, w) in [(25.0, 28.0, 14.0), (39, 27, 24), (236, 33, 23), (258, 31, 16)] {
        context.fill(
          Path(ellipseIn: CGRect(x: x, y: y, width: w, height: 3)),
          with: .color(.white.opacity(0.7)))
      }
    }.shadow(color: Studio.plum.opacity(0.23), radius: 11, y: 10)
  }
}
