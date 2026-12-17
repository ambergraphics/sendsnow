import SwiftUI

struct SnowMail: View {
  @ObservedObject var model: SnowHome
  @Environment(\.accessibilityReduceMotion) var reduced
  @FocusState private var writing: Bool
  @State private var lifted = false
  @State private var release: UUID?
  private var friend: SnowFriend? { model.friends.first { $0.id == model.selected } }
  private var canSend: Bool { model.connected && friend != nil }
  private var sendLabel: String {
    if model.flight != nil { return "Sending…" }
    if model.delivered != nil { return "Delivered" }
    if model.queued != nil { return "Queued" }
    return "Send snowball"
  }
  private var sent: Bool { model.delivered != nil || model.queued != nil }

  var body: some View {
    Stage {
      ZStack {
        Studio.art("Mitten", 321).offset(y: 78)
          .rotationEffect(.degrees(lifted ? -10 : 0))
        Studio.art("Love", 132).rotationEffect(.degrees(lifted ? 36 : 0))
          .offset(x: lifted ? 135 : -13, y: lifted ? -332 : -98)
          .opacity(lifted ? 0 : 1)
      }.shadow(color: .black.opacity(0.25), radius: 12, y: 12)
    } form: {
      VStack(alignment: .leading, spacing: 18) {
        PageTitle("Send a snowball", "Tuck a note inside for someone you love.")
        if model.friends.isEmpty {
          Button {
            model.page = .friends
          } label: {
            HStack {
              Studio.art("Pair", 26)
              Text("Add a friend")
              Spacer()
              Image(systemName: "plus").foregroundStyle(Studio.frost)
            }.padding(.horizontal, 13).frame(height: 46).frost()
          }
        } else {
          HStack(spacing: 10) {
            Text("To").foregroundStyle(Studio.muted)
            if let friend {
              Circle().fill(friend.online ? .mint : .gray).frame(width: 8, height: 8)
                .accessibilityHidden(true)
            }
            Menu {
              ForEach(model.friends) { person in
                Button(person.name + (person.online ? "" : " (offline)")) {
                  model.selected = person.id
                }
              }
              Divider()
              Button("Manage friends") { model.page = .friends }
            } label: {
              Text(verbatim: friend?.name ?? "Choose a friend")
            }.menuStyle(.borderlessButton).accessibilityLabel("Recipient")
              .accessibilityValue(friend?.name ?? "Choose a friend")
          }.padding(.horizontal, 14).frame(height: 46).frost()
        }
        VStack(spacing: 4) {
          TextField(
            "Add a note (optional)",
            text: Binding(get: { model.note }, set: { model.note = String($0.prefix(120)) }),
            axis: .vertical
          )
          .focused($writing).textFieldStyle(.plain).font(.system(size: 15)).lineLimit(
            3, reservesSpace: true)
          HStack {
            Button {
              model.page = .pets
            } label: {
              HStack(spacing: 5) {
                Studio.art("Maple", 22)
                Text(model.pet.isEmpty ? "Visit Maple" : "With Maple")
              }
            }
            Spacer()
            Text("\(model.note.count)/120").monospacedDigit()
          }.font(.system(size: 12)).foregroundStyle(Studio.frost)
        }.padding(14).frost(16, active: writing)
        if model.manuallyOffline {
          mailHint("You’re offline. Go online when you’re ready to send.", "wifi.slash")
        } else if !model.connected {
          mailHint("Connecting automatically. You can write your note now.", "wifi")
        } else if friend?.online == false {
          mailHint("Your snowball can wait in their inbox until they’re back.", "tray")
        }
      }
    } actions: {
      if canSend || model.flight != nil {
        HStack(spacing: 20) {
          SecondaryAction("Preview", "eye", action: model.preview).disabled(model.flight != nil)
          SkyButton(
            sendLabel, sent ? "checkmark" : "paperplane.fill",
            success: sent, action: model.send
          )
          .disabled(model.flight != nil || sent).keyboardShortcut(.return, modifiers: .command)
        }
      } else if model.manuallyOffline {
        HStack(spacing: 20) {
          SecondaryAction("Preview", "eye", action: model.preview)
          SkyButton("Go online", "wifi", action: model.discover)
        }
      } else {
        SkyButton("Try on my Mac", "snowflake", action: model.preview)
      }
    }
    .onChange(of: model.flight) { if let id = $0 { toss(id) } }
    .onChange(of: model.trial) { if let id = $0 { toss(id) } }
  }

  private func mailHint(_ message: String, _ symbol: String) -> some View {
    Label(message, systemImage: symbol)
      .font(.system(size: 13)).foregroundStyle(Studio.frost)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func toss(_ id: UUID) {
    guard !reduced else { return }
    release = id
    withAnimation(.easeIn(duration: 0.31)) { lifted = true }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.54) {
      if id == release { withAnimation(.easeOut(duration: 0.28)) { lifted = false } }
    }
  }
}

struct SnowInbox: View {
  @ObservedObject var model: SnowHome
  var body: some View {
    Stage {
      Sculpture(name: "Letters", size: 314)
    } form: {
      VStack(alignment: .leading, spacing: 17) {
        if model.history.isEmpty {
          PageTitle("Your inbox", "Notes from friends land here, even when you miss the throw.")
        } else {
          PageTitle("Your inbox", "Snowballs from friends and the notes tucked inside.")
          ScrollView {
            VStack(spacing: 10) {
              ForEach(model.history) { item in
                VStack(alignment: .leading, spacing: 7) {
                  HStack {
                    Studio.art(item.pet.isEmpty ? "Love" : item.pet, 26)
                    Text(verbatim: item.sender.name).lineLimit(1)
                    Spacer()
                    Text(item.date, style: Calendar.current.isDateInToday(item.date) ? .time : .date)
                      .foregroundStyle(Studio.muted).font(.caption)
                  }
                  if item.missed {
                    Label("Missed while offline", systemImage: "moon.fill")
                      .font(.system(size: 11, weight: .semibold)).foregroundStyle(Studio.frost)
                      .padding(.horizontal, 8).padding(.vertical, 4)
                      .background(Studio.berry.opacity(0.3), in: Capsule())
                  }
                  Text(verbatim: item.text.isEmpty ? "A snowball for you!" : item.text)
                    .font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                  if model.friends.contains(where: { $0.id == item.sender.id }) {
                    Button {
                      model.selected = item.sender.id
                      model.page = .send
                    } label: {
                      Label("Reply", systemImage: "arrowshape.turn.up.left.fill").foregroundStyle(
                        Studio.ice
                      ).font(.system(size: 12, weight: .semibold))
                    }
                  }
                }.padding(12).frost()
              }
            }
          }.frame(height: 274)
        }
      }
    } actions: {
      SkyButton(
        model.friends.isEmpty ? "Add a friend" : "Send a snowball",
        model.friends.isEmpty ? "person.badge.plus" : "paperplane.fill"
      ) {
        model.page = model.friends.isEmpty ? .friends : .send
      }
    }
  }
}
