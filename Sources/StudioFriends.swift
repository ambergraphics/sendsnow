import SwiftUI

struct FriendRoom: View {
  @ObservedObject var model: SnowHome
  @State private var code = ""
  @State private var adding = false
  @State private var removing: SnowFriend?
  private var hasPeople: Bool { !model.friends.isEmpty || !model.requests.isEmpty }
  private var addingCode: Bool { model.connected && (!hasPeople || adding) }
  private var pageDetail: String {
    if addingCode {
      return "Both devices need to be online. One of you sends an invite using the code, and the other accepts."
    }
    if model.manuallyOffline { return "Snowballs you miss will land in your inbox when you’re back online." }
    if !model.connected { return "Reconnecting automatically. Your friends are saved." }
    return "Add someone once and send them snow anytime you’re online."
  }
  private var enteredCode: String {
    let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
    let compact = trimmed.filter { !$0.isWhitespace }
    return compact.utf8.count <= 6 && compact.utf8.allSatisfy { (48...57).contains($0) }
      ? compact : trimmed
  }
  private var canInvite: Bool {
    let bytes = enteredCode.utf8
    let short = bytes.count == 6 && bytes.allSatisfy { (48...57).contains($0) }
    let legacy = bytes.count == 65 && bytes.allSatisfy {
      (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        || $0 == 45 || $0 == 95
    }
    return addingCode && !model.findingFriend && (short || legacy)
  }

  var body: some View {
    Stage {
      Sculpture(name: "Pair", size: 279)
    } form: {
      VStack(alignment: .leading, spacing: 14) {
        PageTitle(addingCode ? "Add a friend" : "Friends", pageDetail)
        DisplayNameField(name: $model.name)
        if addingCode {
          FriendCodeCard(
            code: model.shortCode, preparing: model.preparingCode,
            copy: { model.copyShortCode() }, refresh: model.refreshPairing)
          VStack(alignment: .leading, spacing: 6) {
            Text("Enter their code").font(.system(size: 13, weight: .semibold))
            TextField("000000", text: $code)
              .font(.system(size: 15, weight: .medium, design: .monospaced))
              .textFieldStyle(.plain).padding(.horizontal, 14).frame(height: 42).frost()
              .accessibilityLabel("Enter your friend’s code")
              .disabled(model.findingFriend)
              .onSubmit(sendInvite)
          }
        } else if hasPeople {
          ScrollView {
            VStack(spacing: 8) {
              ForEach(model.requests) { person in
                personRow(person, requested: true)
              }
              ForEach(model.friends) { person in
                personRow(person, requested: false)
              }
            }
          }.frame(maxHeight: 178)
        }
      }.frame(maxHeight: 406)
    } actions: {
      HStack(spacing: 20) {
        if addingCode {
          if hasPeople { SecondaryAction("Back to friends", "chevron.left") { adding = false } }
          SkyButton(
            model.findingFriend ? "Finding friend…" : "Send invite", "paperplane.fill",
            action: sendInvite
          ).disabled(!canInvite)
        } else if model.connected {
          SkyButton("Add a friend", "person.badge.plus") { adding = true }
        } else if model.manuallyOffline {
          SkyButton("Go online", "wifi", action: model.discover)
        }
      }
    }
    .onAppear { if addingCode { model.openPairing() } }
    .onChange(of: addingCode) { visible in
      if visible && model.page == .friends { model.openPairing() }
      else { model.closePairing() }
    }
    .onDisappear { model.closePairing() }
    .onChange(of: model.requests.count) { count in if count > 0 { adding = false } }
    .onChange(of: model.status) { status in
      if status.hasPrefix("Request sent") {
        code = ""
        adding = false
      }
    }
    .alert(
      "Remove \(removing?.name ?? "friend")?",
      isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
      presenting: removing
    ) { person in
      Button("Remove", role: .destructive) { model.remove(person) }
      Button("Cancel", role: .cancel) {}
    }
  }

  private func sendInvite() {
    if canInvite { model.add(enteredCode) }
  }

  private func personRow(_ f: SnowFriend, requested: Bool) -> some View {
    HStack(spacing: 9) {
      Text(String(f.name.prefix(1)).uppercased()).font(
        .system(size: 16, weight: .bold, design: .rounded)
      )
      .frame(width: 33, height: 33).background(Studio.violet.gradient, in: Circle())
      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: f.name).lineLimit(1)
        Text(requested ? "Invitation" : (f.online ? "Online" : "Offline"))
        .font(.system(size: 11)).foregroundStyle(Studio.muted)
      }
      Spacer(minLength: 0)
      if requested {
        Button("Decline") { model.respond(f, accept: false) }.disabled(!model.connected)
        Button("Accept") { model.respond(f, accept: true) }.foregroundStyle(Studio.ice).disabled(
          !model.connected)
      } else {
        Button {
          model.selected = f.id
          model.page = .send
        } label: {
          Studio.art("Plane", 25)
        }.accessibilityLabel("Send a snowball to \(f.name)")
        Button {
          removing = f
        } label: {
          Image(systemName: "minus.circle").frame(width: 22, height: 32)
        }.accessibilityLabel("Remove friend")
      }
    }.padding(10).frost()
  }
}

struct DisplayNameField: View {
  @Binding var name: String
  @FocusState private var editing: Bool

  var body: some View {
    HStack(spacing: 9) {
      Image(systemName: "person.crop.circle.fill")
        .font(.system(size: 19)).foregroundStyle(Studio.frost)
        .accessibilityHidden(true)
      Text("Display name").font(.system(size: 13, weight: .semibold))
        .layoutPriority(1).accessibilityHidden(true)
      TextField(
        "Your name",
        text: Binding(get: { name }, set: { name = String($0.prefix(20)) })
      )
      .textFieldStyle(.plain).multilineTextAlignment(.trailing)
      .focused($editing).accessibilityLabel("Display name")
      .help("Friends see this name. You can use up to 20 characters.")
      Button {
        editing = true
      } label: {
        Image(systemName: "pencil").font(.system(size: 12, weight: .semibold))
          .foregroundStyle(Studio.frost).frame(width: 24, height: 26)
      }.buttonStyle(SnowPress()).accessibilityLabel("Edit display name")
    }
    .padding(.horizontal, 13).frame(height: 46).frost(active: editing)
  }
}

struct FriendCodeCard: View {
  let code: String?
  let preparing: Bool
  let copy: () -> Bool
  let refresh: () -> Void
  @State private var copyFeedback: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Your friend code")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Studio.frost)
        .accessibilityHidden(true)
      HStack(spacing: 8) {
        Text(verbatim: code ?? "––––––")
          .font(.system(size: 32, weight: .semibold, design: .monospaced))
          .tracking(3).lineLimit(1).minimumScaleFactor(0.7)
          .foregroundStyle(code == nil ? Studio.muted : .white)
          .textSelection(.enabled)
          .accessibilityLabel("Your friend code")
          .accessibilityValue(Text(verbatim: spokenCode))
        Spacer(minLength: 0)
        Button {
          copyFeedback = copy() ? "Copied" : "Try again"
        } label: {
          Label(copyFeedback ?? "Copy", systemImage: copyFeedback == "Copied" ? "checkmark" : "doc.on.doc")
            .font(.system(size: 13, weight: .semibold)).lineLimit(1)
            .frame(width: 92, height: 34).frost(17, active: true)
        }
        .buttonStyle(SnowPress()).disabled(code == nil)
        .accessibilityLabel("Copy your friend code")
        .accessibilityValue(Text(verbatim: copyFeedback ?? ""))
      }
      HStack(spacing: 4) {
        Text(preparing ? "Getting your code…" : code == nil ? "Get a new code to share." : "Valid for 5 minutes")
          .font(.system(size: 12)).foregroundStyle(Studio.muted)
        Spacer(minLength: 0)
        Button("New code", action: refresh)
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(Studio.ice)
          .disabled(preparing)
          .accessibilityLabel("Generate a new friend code")
      }
    }
    .padding(.horizontal, 15).padding(.vertical, 12).frost(18, active: true)
    .onChange(of: code) { _ in copyFeedback = nil }
    .task(id: copyFeedback) {
      guard copyFeedback != nil else { return }
      try? await Task.sleep(nanoseconds: 2_500_000_000)
      if !Task.isCancelled { copyFeedback = nil }
    }
  }

  private var spokenCode: String {
    code?.map { String($0) }.joined(separator: " ") ?? "Unavailable"
  }
}
