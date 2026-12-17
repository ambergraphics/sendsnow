import SwiftUI

private struct SnowSendChip: View {
  let active: Bool
  var body: some View {
    Label("Send snowball", systemImage: "paperplane.fill")
      .font(.system(size: 14, weight: .semibold, design: .rounded))
      .foregroundStyle(active ? Studio.plum : .white)
      .frame(width: SnowSendTarget.size.width, height: SnowSendTarget.size.height)
      .background(active ? Color.white : Studio.plum.opacity(0.94), in: Capsule())
      .overlay { Capsule().strokeBorder(.white.opacity(active ? 0.95 : 0.56), lineWidth: 1) }
      .accessibilityHidden(true)
  }
}

private final class SnowNoteDraft: ObservableObject {
  @Published var note = ""
  @Published var recipient: String
  @Published var sending = false
  @Published var result = ""
  @Published var sent = false

  init(model: SnowHome) {
    recipient = model.selected.flatMap { choice in
      model.friends.first { $0.id == choice }?.id
    } ?? model.friends.first(where: \.online)?.id ?? model.friends.first?.id ?? ""
  }
}

private struct SnowNotePopover: View {
  @ObservedObject var model: SnowHome
  @ObservedObject var draft: SnowNoteDraft
  @FocusState private var writing: Bool
  let send: () -> Void
  let close: () -> Void
  let openFriends: () -> Void

  private var chosen: SnowFriend? { model.friends.first { $0.id == draft.recipient } }
  private var canSend: Bool {
    model.connected && chosen != nil && model.flight == nil
      && !draft.sending && !draft.sent && draft.note.utf8.count <= 800
  }

  private var hint: String {
    if !draft.result.isEmpty { return draft.result }
    if draft.note.utf8.count > 800 { return "Try a shorter note." }
    if model.friends.isEmpty { return "Add someone in Friends first." }
    if model.manuallyOffline { return "Go online to send this snowball." }
    if !model.connected { return "Connecting automatically…" }
    if chosen?.online == false { return "This can wait in their inbox until they’re back." }
    return " "
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Studio.art("Love", 30)
        Text("Send snowball").font(.system(size: 17, weight: .semibold, design: .rounded))
        Spacer()
        Button(action: close) {
          Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
            .frame(width: 27, height: 27)
        }.buttonStyle(.plain).accessibilityLabel("Close snowball note").disabled(draft.sending)
      }
      if !model.friends.isEmpty {
        Picker("To", selection: $draft.recipient) {
          if chosen == nil { Text("Choose a friend").tag("") }
          ForEach(model.friends) {
            Text($0.online ? $0.name : "\($0.name) · Offline").tag($0.id)
          }
        }.disabled(draft.sending || draft.sent)
      }
      TextField("Add a note (optional)", text: Binding(get: { draft.note }, set: {
        draft.note = String($0.prefix(120))
        draft.result = ""
      }), axis: .vertical)
        .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(2, reservesSpace: true)
        .focused($writing).disabled(draft.sending || draft.sent)
        .padding(9).frost(12, active: writing)
      Text(hint).font(.system(size: 12)).foregroundStyle(Studio.frost).lineLimit(2)
        .frame(height: 32, alignment: .topLeading)
      HStack(spacing: 8) {
        Text("\(draft.note.count)/120").font(.system(size: 12)).monospacedDigit()
          .foregroundStyle(Studio.frost)
        Spacer()
        if model.friends.isEmpty {
          SecondaryAction("Friends", "person.2", action: openFriends)
        } else if model.manuallyOffline {
          SecondaryAction("Go online", "wifi", action: model.discover)
        }
        Button(draft.sent ? "Sent" : draft.sending ? "Sending…" : "Send", action: send)
          .buttonStyle(.borderedProminent).tint(Studio.berry)
          .keyboardShortcut(.return, modifiers: .command).disabled(!canSend)
      }
    }
    .padding(14).frame(width: 306, height: 256, alignment: .topLeading)
    .foregroundStyle(.white).environment(\.colorScheme, .dark).snowFocusStyle()
    .background {
      let card = RoundedRectangle(cornerRadius: 19, style: .continuous)
      card.fill(LinearGradient(colors: [Color(red: 0.40, green: 0.17, blue: 0.23), Studio.plum],
                               startPoint: .topLeading, endPoint: .bottomTrailing))
      card.strokeBorder(.white.opacity(0.22))
    }
    .onAppear { writing = true }
  }
}

private final class SnowNotePanel: NSPanel {
  var escape: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  override func cancelOperation(_ sender: Any?) { escape?() }
}

final class DesktopSnowMail {
  private let model: SnowHome
  private let openFriends: () -> Void
  private var targetPanel: NSPanel?
  private var targetView: NSHostingView<SnowSendChip>?
  private var targetFrame = CGRect.zero
  private var activeTarget = false
  private weak var aimingBall: Snowball?
  private weak var parcel: Snowball?
  private var notePanel: SnowNotePanel?
  private var draft: SnowNoteDraft?

  init(model: SnowHome, openFriends: @escaping () -> Void) {
    self.model = model
    self.openFriends = openFriends
  }

  func handle(_ action: DesktopSnowGesture, ball: Snowball, origin: CGPoint, screen: NSScreen) -> Bool {
    switch action {
    case let .drag(from, point):
      guard notePanel == nil, model.flight == nil else { return false }
      if aimingBall !== ball || targetPanel == nil {
        hideTarget()
        aimingBall = ball
        showTarget(near: from.offsetBy(origin), screen: screen)
      }
      let active = targetFrame.contains(point.offsetBy(origin))
      if activeTarget != active {
        activeTarget = active
        targetView?.rootView = SnowSendChip(active: active)
      }
    case let .release(point, velocity):
      guard notePanel == nil, model.flight == nil, aimingBall === ball,
        SnowSendTarget.caught(point.offsetBy(origin), velocity: velocity, by: targetFrame)
      else { return false }
      let anchor = targetFrame
      hideTarget()
      parcel = ball
      DispatchQueue.main.async { [weak self, weak ball] in
        if let ball { self?.openNote(for: ball, at: anchor, screen: screen) }
      }
      return true
    case .end:
      if aimingBall === ball { hideTarget() }
      if parcel === ball && !ball.waitingForMail { dismiss() }
    }
    return false
  }

  func testNoteHandoff(on screen: NSScreen) {
    let ball = Snowball()
    let source = CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY)
    let target = SnowSendTarget.frame(near: source, inside: screen.visibleFrame)
    let destination = CGPoint(x: target.midX, y: target.midY)
    defer { dismiss() }

    _ = handle(.drag(from: source, to: destination), ball: ball, origin: .zero, screen: screen)
    precondition(targetPanel?.ignoresMouseEvents == true && activeTarget)
    precondition(handle(.release(at: destination, velocity: .zero), ball: ball, origin: .zero,
                        screen: screen))
    ball.waitingForMail = true
    openNote(for: ball, at: target, screen: screen)
    precondition(notePanel?.isVisible == true && draft != nil && targetPanel == nil)
    if let frame = notePanel?.frame { precondition(screen.visibleFrame.contains(frame)) }
    notePanel?.cancelOperation(nil)
    precondition(notePanel == nil && !ball.waitingForMail)
    print("PASS: desktop send target, floating note, Escape returns the snowball")
  }

  private func showTarget(near source: CGPoint, screen: NSScreen) {
    targetFrame = SnowSendTarget.frame(near: source, inside: screen.visibleFrame)
    guard !targetFrame.isEmpty else { return }
    let panel = NSPanel(contentRect: targetFrame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    configure(panel)
    panel.ignoresMouseEvents = true
    let view = NSHostingView(rootView: SnowSendChip(active: false))
    view.sizingOptions = []
    panel.contentView = view
    targetPanel = panel
    targetView = view
    panel.orderFrontRegardless()
  }

  private func configure(_ panel: NSPanel) {
    panel.level = .popUpMenu
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
  }

  private func openNote(for ball: Snowball, at target: CGRect, screen: NSScreen) {
    guard parcel === ball, ball.waitingForMail, notePanel == nil else { return }
    let state = SnowNoteDraft(model: model)
    let visible = screen.visibleFrame.insetBy(dx: 8, dy: 8)
    let width: CGFloat = 306
    let height: CGFloat = 256
    let frame = CGRect(x: min(max(target.midX - width / 2, visible.minX), visible.maxX - width),
                       y: min(max(target.midY - height / 2, visible.minY), visible.maxY - height),
                       width: width, height: height).integral
    let panel = SnowNotePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
    configure(panel)
    panel.escape = { [weak self, weak state] in
      if state?.sending == false { self?.dismiss() }
    }
    let host = NSHostingView(rootView: SnowNotePopover(model: model, draft: state, send: {
      [weak self, weak ball, weak state] in
      if let ball, let state { self?.send(state, ball: ball) }
    }, close: { [weak self] in self?.dismiss() }, openFriends: { [weak self] in
      self?.dismiss()
      self?.openFriends()
    }))
    host.sizingOptions = []
    panel.contentView = host
    notePanel = panel
    draft = state
    panel.makeKeyAndOrderFront(nil)
  }

  private func send(_ state: SnowNoteDraft, ball: Snowball) {
    guard !state.sending && !state.sent, ball.waitingForMail else { return }
    state.sending = true
    state.result = ""
    if model.sendSnowball(to: state.recipient, note: state.note, complete: {
      [weak self, weak state, weak ball] success, message in
      state?.sending = false
      state?.result = message
      if !success && (state == nil || self?.draft !== state) {
        ball?.waitingForMail = false
      }
      if success {
        if ball?.waitingForMail == true { ball?.reset() }
        state?.sent = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) { [weak self, weak state] in
          if let self, let state, self.draft === state { self.dismiss() }
        }
      }
    }) == nil {
      state.sending = false
      state.result = model.status
    }
  }

  private func hideTarget() {
    targetPanel?.orderOut(nil)
    targetPanel = nil
    targetView = nil
    aimingBall = nil
    activeTarget = false
    targetFrame = .zero
  }

  func dismiss() {
    hideTarget()
    if draft?.sending != true { parcel?.waitingForMail = false }
    parcel = nil
    notePanel?.orderOut(nil)
    notePanel = nil
    draft = nil
  }
}

private extension CGPoint {
  func offsetBy(_ origin: CGPoint) -> CGPoint {
    CGPoint(x: x + origin.x, y: y + origin.y)
  }
}
