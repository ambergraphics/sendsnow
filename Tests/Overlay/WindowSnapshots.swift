import Cocoa

func checkWindowSnapshotFixtures() {
  let main = CGRect(x: 125, y: -70, width: 640, height: 410)
  func row(
    _ id: Int, _ frame: CGRect = main, pid: Int = 700, layer: Int = 0,
    alpha: Double = 1, visible: Bool = true
  ) -> [String: Any] {
    [
      kCGWindowNumber as String: NSNumber(value: id),
      kCGWindowOwnerPID as String: pid,
      kCGWindowOwnerName as String: "Codex",
      kCGWindowLayer as String: layer,
      kCGWindowAlpha as String: alpha,
      kCGWindowIsOnscreen as String: visible,
      kCGWindowBounds as String: frame.dictionaryRepresentation
    ]
  }
  let rows = WindowSnapshot.surfaces(in: [
    row(40, alpha: 0.6),
    row(41, visible: false),
    row(42, main.insetBy(dx: -5, dy: -4)),
    row(43, CGRect(x: 155, y: 145, width: 480, height: 84), layer: 3),
    row(44),
    row(44), // Ignore a duplicate identity while keeping front-to-back order.
    row(45, main.offsetBy(dx: 715, dy: 45)),
    row(46, layer: 3, alpha: 0.8),
    row(47, pid: 5, layer: 3)
  ], ownPID: 5)
  precondition(rows.map(\.id) == [42, 43, 44, 45])
  let split = splitSurfaces(rows)
  precondition(split.windows.map(\.id) == [44, 45] && split.popups == [rows[1].frame])
  let roof = CGRect(x: 290, y: 282, width: 920, height: 464)
  let genie = CGRect(x: 354, y: 409, width: 852, height: 465)
  precondition(WindowSnapshot.isCollapsingTowardDock(from: roof, to: genie))
  precondition(!WindowSnapshot.isCollapsingTowardDock(from: roof, to: roof.offsetBy(dx: 200, dy: 350)))
  precondition(!WindowSnapshot.isCollapsingTowardDock(from: roof,
    to: CGRect(x: 410, y: 350, width: 800, height: 396)))
  precondition(!WindowSnapshot.isCollapsingTowardDock(from: roof,
    to: CGRect(x: 290, y: 282, width: 680, height: 340)))
  print("PASS: Quartz fixtures keep opaque normal Codex windows, exclude translucent/hidden copies, and separate outlines and popup geometry")
}

func checkNativeWindowSnapshots() {
  guard let screen = NSScreen.screens.first, let displayID = screen.snowDisplayID
  else { preconditionFailure("Native window snapshot test requires a GUI display") }
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)
  let rect = CGRect(x: screen.visibleFrame.midX - 220, y: screen.visibleFrame.midY - 140,
                    width: 440, height: 250)
  let window = NSWindow(contentRect: rect, styleMask: [.titled, .miniaturizable],
                        backing: .buffered, defer: false)
  let panel = NSPanel(contentRect: rect.insetBy(dx: -12, dy: -10),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  window.title = "SendSnow snapshot test"
  window.animationBehavior = .none
  panel.animationBehavior = .none
  panel.isOpaque = false
  panel.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.35)
  panel.alphaValue = 0.65
  panel.ignoresMouseEvents = true
  panel.hidesOnDeactivate = false
  defer {
    panel.orderOut(nil)
    window.orderOut(nil)
  }
  window.orderFrontRegardless()
  panel.orderFrontRegardless()

  let windowID = CGWindowID(window.windowNumber)
  let panelID = CGWindowID(panel.windowNumber)
  let geometry = SnowScreenGeometry(screen, displayID: displayID)
  let scene = Snow(size: screen.frame.size)
  scene.origin = screen.frame.origin
  scene.screenGeometry = geometry
  scene.reduced = true

  func waitUntil(_ description: String, _ condition: () -> Bool) -> Double {
    let start = ProcessInfo.processInfo.systemUptime
    while ProcessInfo.processInfo.systemUptime - start < 2 {
      if condition() { return ProcessInfo.processInfo.systemUptime - start }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.008))
    }
    preconditionFailure(description)
  }
  _ = waitUntil("Fixtures failed to reach WindowServer") {
    guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
      as? [[String: Any]] else { return false }
    let ids = Set(raw.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    return ids.contains(windowID) && ids.contains(panelID)
  }
  let rows = WindowSnapshot.read()!
  precondition(rows.contains { $0.id == windowID } && !rows.contains { $0.id == panelID })
  precondition(WindowSnapshot.allWindowIDs()?.contains(panelID) == true)
  let hit = NSWindow.windowNumber(at: CGPoint(x: window.frame.midX, y: window.frame.midY),
                                  belowWindowWithWindowNumber: 0)
  precondition(hit == window.windowNumber, "Transparent panel intercepted the normal window")
  print("PASS: native transparent auxiliary NSPanel excluded while its ordinary NSWindow remains and receives hits")

  let starting = window.frame.origin
  let positions = [starting, starting.offsetBy(dx: 0, dy: -2), starting.offsetBy(dx: 0, dy: -4),
                   starting.offsetBy(dx: 0, dy: -1), starting.offsetBy(dx: 84, dy: -73), starting]
  var firstBank: Bank?
  var longest: Double = 0
  for origin in positions {
    window.setFrameOrigin(origin)
    let expectedFrame = window.frame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
    let elapsed = waitUntil("Shared snapshot failed to publish moved native window") {
      let now = ProcessInfo.processInfo.systemUptime
      scene.updateWindows(at: now, dragging: true)
      guard let valid = WindowSnapshot.shared.rows.first(where: { $0.id == windowID }),
        geometry.localFrame(valid.frame) == expectedFrame
      else { return false }
      guard let bank = scene.banks.first(where: { $0.id == windowID })
      else { preconditionFailure("Visible native window received no drift") }
      precondition(bank.edge.minY == expectedFrame.maxY && bank.edge.minX == expectedFrame.minX + 12)
      precondition(bank.node.position == bank.edge.origin)
      if let firstBank { precondition(bank === firstBank) } else { firstBank = bank }
      return true
    }
    longest = max(elapsed, longest)
  }
  window.orderOut(nil)
  _ = waitUntil("Ordered-out native window remained visible") {
    guard let rows = WindowSnapshot.read() else { return false }
    return !rows.contains(where: { $0.id == windowID })
  }
  precondition(WindowSnapshot.allWindowIDs()?.contains(windowID) == true)
  print(String(format: "PASS: native slow down, reversal, diagonal and return share one edge/bank timestamp and identity (max poll to accepted frame %.1f ms)", longest * 1000))
}

private extension CGPoint {
  func offsetBy(dx: CGFloat, dy: CGFloat) -> CGPoint {
    CGPoint(x: x + dx, y: y + dy)
  }
}
