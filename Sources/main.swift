import Cocoa
import SpriteKit

final class Flurry: NSObject, NSApplicationDelegate, NSMenuDelegate {
  lazy var home = SnowHome(prefs)
  var dashboard: NSWindow?
  var controls: QuickPanel?
  lazy var notch = SnowNotch(model: home) { [weak self] page in self?.show(page) }
  var skies = [AmbientSnow]()
  var sleepingNow = false
  var giftEnd = Date.distantPast
  var sliderSave: DispatchWorkItem?
  var maplePointerTimer: Timer?
  lazy var mapleMenu = MapleMenu(model: home) { [weak self] in self?.show(.pets) }
  lazy var desktopSnowMail = DesktopSnowMail(model: home) { [weak self] in self?.show(.friends) }
  var syncing = false
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  let menu = NSMenu()
  var overlays = [(NSWindow, SKView, Snow)]()
  var paused = false
  var grips = [GripPanel]()
  var showBall = true
  let sensors = MotionSensors()
  let weather = SnowWeather()
  let wallpapers = WinterWallpapers()
  private let testDomain = "SendSnow.tests." + UUID().uuidString
  lazy var prefs: UserDefaults = isTest ? UserDefaults(suiteName: testDomain)! : .standard
  var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  func applicationDidFinishLaunching(_ notification: Notification) {
    prefs.register(defaults: [
      "density": reduced ? 0 : 1, "piles": isTest, "economy": !isTest, "notch": true,
      "overApps": true, "corner": true,
    ])
    showBall = prefs.bool(forKey: "corner")
    item.button?.image = NSImage(
      systemSymbolName: "snowflake", accessibilityDescription: "SendSnow")
    item.button?.toolTip = "SendSnow"
    menu.delegate = self
    item.button?.target = self
    item.button?.action = #selector(statusClick(_:))
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(refresh),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    prefs.register(defaults: ["motion": true, "directScoop": true])
    let nc = NSWorkspace.shared.notificationCenter
    nc.addObserver(
      self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
    nc.addObserver(
      self, selector: #selector(waking), name: NSWorkspace.didWakeNotification, object: nil)
    nc.addObserver(
      self, selector: #selector(updateBudget),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
    nc.addObserver(
      self, selector: #selector(spaceChanged),
      name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    rebuild()
    if !isTest { setupHome() }
    if CommandLine.arguments.contains("--test") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.testPresentation() }
    }
  }

  func applicationDidChangeScreenParameters(_ notification: Notification) {
    dismissControls()
    rebuild()
  }

  @objc func spaceChanged() {
    dismissControls()
    refreshWindowGeometry()
  }

  private func refreshWindowGeometry() {
    WindowSnapshot.shared.invalidate()
    for (_, _, scene) in overlays {
      scene.nextScan = 0
      scene.lastScan = 0
      scene.seenGeometry = -1
      scene.previous = nil
    }
  }

  func menuWillOpen(_ menu: NSMenu) {
    guard let item = menu.items.first(where: { ($0.representedObject as? String) == "motion" })
    else { return }
    item.title = "MacBook Tilt and Lid"
    if item.state == .on && !paused {
      let angle = sensors.angle.map { " · lid \(Int($0))°" } ?? ""
      let accel =
        sensors.hasAccel
        ? " · tilt \(Int(abs(sensors.rollDegrees).rounded()))°" : " · tilt unavailable"
      item.title += reduced ? " · Reduce Motion" : angle + accel
    }
  }
  @objc func sleeping() {
    sleepingNow = true
    dismissControls()
    updateSnow()
    notch.close()
  }
  @objc func waking() {
    sleepingNow = false
    rebuild()
    refreshWindowGeometry()
  }
  func applicationWillTerminate(_ notification: Notification) {
    sensors.stop()
    if isTest {
      prefs.removePersistentDomain(forName: testDomain)
    } else {
      prefs.set(home.intensityPercent, forKey: "intensityPercent")
    }
  }
  func rebuild() {
    let existing = Dictionary(uniqueKeysWithValues: skies.enumerated().compactMap { index, sky in
      sky.displayID.map { ($0, index) }
    })
    var unused = Set(overlays.indices)
    var nextOverlays = [(NSWindow, SKView, Snow)]()
    var nextSkies = [AmbientSnow]()
    var nextGrips = [GripPanel]()
    var geometryChanged = false
    for screen in NSScreen.screens {
      guard let displayID = screen.snowDisplayID else { continue }
      let geometry = SnowScreenGeometry(screen, displayID: displayID)
      let frame = geometry.frame
      if let index = existing[displayID] {
        unused.remove(index)
        let (window, view, scene) = overlays[index]
        let sky = skies[index]
        let grip = grips[index]
        if scene.screenGeometry != geometry {
          geometryChanged = true
          scene.screenGeometry = geometry
          scene.origin = frame.origin
          scene.size = frame.size
          if window.frame != frame {
            window.setFrame(frame, display: false)
            sky.move(to: frame)
            scene.scoopPanel?.orderOut(nil)
          }
        }
        let area = screen.visibleFrame
        let gripOrigin = CGPoint(x: area.maxX - 78, y: area.minY + 24)
        if grip.frame.origin != gripOrigin {
          grip.setFrameOrigin(gripOrigin)
          scene.ball.home = CGPoint(x: grip.frame.midX - frame.minX, y: grip.frame.midY - frame.minY)
        }
        nextSkies.append(sky)
        nextGrips.append(grip)
        nextOverlays.append((window, view, scene))
        continue
      }
      geometryChanged = true
      let overlay = SnowOverlay(geometry)
      let (window, view, scene) = (overlay.window, overlay.view, overlay.scene)
      scene.neighboringBankSample = { [weak self, weak scene] id, x, time in
        guard let self, let scene else { return nil }
        return self.overlays.compactMap { _, _, candidate in
          candidate === scene ? nil : candidate.localBankSample(for: id, windowX: x, at: time)
        }.max { $0.recordedAt < $1.recordedAt }
      }
      scene.onDesktopSnow = { [weak self, weak scene] ball, gesture in
        guard let self, let scene,
              let current = NSScreen.screens.first(where: { $0.snowDisplayID == displayID })
        else { return false }
        return self.desktopSnowMail.handle(gesture, ball: ball, origin: scene.origin, screen: current)
      }
      nextGrips.append(BallGrip.panel(for: screen, scene: scene))
      _ = BallGrip.panel(for: screen, scene: scene, drift: true)
      scene.weather = weather
      nextSkies.append(AmbientSnow(screen))
      nextOverlays.append((window, view, scene))
    }
    for index in unused {
      let (window, view, scene) = overlays[index]
      skies[index].stop()
      grips[index].orderOut(nil)
      scene.scoopPanel?.orderOut(nil)
      view.presentScene(nil)
      window.orderOut(nil)
    }
    skies = nextSkies
    grips = nextGrips
    overlays = nextOverlays
    if geometryChanged || !unused.isEmpty { refreshWindowGeometry() }
    refresh()
  }

  @objc func updateBudget() { updateSnow() }

  @objc func refresh() {
    syncHome()
    if !isTest { notch.update(enabled: prefs.bool(forKey: "notch")) }
    for (_, _, s) in overlays {
      s.gravity.bumpsEnabled = prefs.bool(forKey: "motion") && prefs.bool(forKey: "bumps")
      s.directScoop = prefs.bool(forKey: "directScoop")
      s.inverted = prefs.bool(forKey: "invert")
      s.extras.treeEnabled = prefs.bool(forKey: "tree")
      s.nextScan = 0
    }
    updateSnow()
    rebuildMenu()
  }

  func rebuildMenu() {
    menu.removeAllItems()
    func add(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
      let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
      entry.target = self
      return entry
    }
    _ = add("Open SendSnow…", #selector(openHome), "o")
    menu.addItem(.separator())
    let tip = menu.addItem(
      withTitle: simple ? "Lightweight snowfall" : "Drag snow or double-click a drift", action: nil,
      keyEquivalent: "")
    tip.isEnabled = false
    if !paused { _ = add("Build a Snowman", #selector(buildMan)) }
    let mode = add("Scoop from Drifts", #selector(setting(_:)))
    mode.representedObject = "directScoop"
    mode.state = prefs.bool(forKey: "directScoop") ? .on : .off
    add("Show Corner Snowball", #selector(toggleBall)).state = showBall ? .on : .off
    if !paused { _ = add("Throw a Snowball", #selector(toss), "b") }
    menu.addItem(.separator())
    _ = add(paused ? "Resume Snow" : "Pause Snow", #selector(toggle))
    menu.addItem(.separator())
    for (i, name) in ["Light · 20%", "Steady · 50%", "Heavy · 100%"].enumerated() {
      let entry = add(name, #selector(choose(_:)))
      entry.tag = i
      entry.state = home.intensityPercent == [20, 50, 100][i] ? .on : .off
    }
    menu.addItem(.separator())
    add("Snow over Apps", #selector(toggleOverApps)).state = home.overApps ? .on : .off
    add("Snowdrifts", #selector(piles)).state = prefs.bool(forKey: "piles") ? .on : .off
    if !reduced && !paused { _ = add("Gust of Wind", #selector(blow)) }
    _ = add("Clear Snow", #selector(clearSnow))
    for (key, title) in [
      ("tree", "Christmas Tree"), ("motion", "MacBook Tilt and Lid"),
      ("bumps", "Respond to Bumps"), ("invert", "Invert Tilt"),
    ] {
      let entry = add(title, #selector(setting(_:)))
      entry.representedObject = key
      entry.state = prefs.bool(forKey: key) ? .on : .off
    }
    menu.addItem(withTitle: "City Weather", action: nil, keyEquivalent: "").submenu =
      weather.menu()
    menu.addItem(withTitle: "Winter Wallpapers", action: nil, keyEquivalent: "").submenu =
      wallpapers.menu()
    menu.addItem(.separator())
    _ = add("Quit SendSnow", #selector(quit), "q")
  }

  @objc func toggleOverApps() { home.overApps.toggle() }
  @objc func clearSnow() {
    desktopSnowMail.dismiss()
    overlays.forEach { $0.2.clearSnow() }
  }
  @objc func setting(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String else { return }
    prefs.set(!prefs.bool(forKey: key), forKey: key)
    refresh()
  }
  @objc func choose(_ sender: NSMenuItem) {
    home.intensityPercent = [20, 50, 100][sender.tag]
    if paused { toggle() } else { refresh() }
  }
  @objc func piles() {
    if !home.overApps { home.overApps = true }
    prefs.set(!prefs.bool(forKey: "piles"), forKey: "piles")
    refresh()
  }
  @objc func toggleBall() {
    showBall.toggle()
    prefs.set(showBall, forKey: "corner")
    refresh()
  }
  @objc func buildMan() {
    enablePlay()
    guard
      let s = overlays.first(where: { $0.0.frame.contains(NSEvent.mouseLocation) })?.2
        ?? overlays.first?.2
    else { return }
    if s.banks.isEmpty { s.scan(at: ProcessInfo.processInfo.systemUptime) }
    let ledge = s.banks.first {
      $0.id != 0 && $0.edge.width > 115 && $0.edge.maxY < s.size.height - 155
    }
    guard let b = ledge ?? s.banks.first else { return }
    s.extras.buildSnowman(on: b, in: s)
  }
  @objc func toss() {
    enablePlay()
    if !showBall {
      showBall = true
      refresh()
    }
    guard
      let scene = overlays.first(where: { $0.0.frame.contains(NSEvent.mouseLocation) })?.2
        ?? overlays.first?.2
    else { return }
    let b = scene.ball
    guard b.phase == .ready else { return }
    b.begin(b.home, at: 0)
    scene.extras.arm(at: b.home, radius: b.radius)
    b.launch(CGVector(dx: -scene.size.width * 0.68, dy: sqrt(2 * 1850 * scene.size.height * 0.6)))
  }
  @objc func blow() {
    enablePlay()
    overlays.forEach { $0.2.gust = 290 }
  }
  @objc func toggle() {
    paused.toggle()
    refresh()
  }
  @objc func quit() { NSApp.terminate(nil) }

  func test() {
    let (w, v, s) = overlays[0]
    print(
      "SENSORS: built-in", s.sensors != nil, "accel", sensors.hasAccel, "lid", sensors.angle as Any)
    if s.last == 0 { s.update(ProcessInfo.processInfo.systemUptime) }
    precondition(w.isVisible && w.ignoresMouseEvents && (s.fullscreen || !s.flakes.isEmpty))
    let spans = ledges(
      [CGRect(x: 100, y: 50, width: 90, height: 140), CGRect(x: 0, y: 0, width: 300, height: 100)],
      in: CGRect(x: 0, y: 0, width: 500, height: 500))
    precondition(spans.count == 3 && spans[1].1.maxX == 100 && spans[2].1.minX == 190)
    let probe = Snow(size: CGSize(width: 1000, height: 1000))
    probe.nextPowerCheck = 100
    probe.nextScan = 100
    probe.reduced = true
    probe.density = 2
    probe.update(1)
    precondition(probe.flakes.count == 230)
    probe.density = 0
    for i in 1...20 { probe.update(1 + Double(i) / 30) }
    precondition((40...48).contains(probe.flakes.count))
    probe.density = 2
    probe.update(2)
    precondition(probe.flakes.count >= 225)
    print("PASS: density changes and live edges", s.banks.count)
    let b = Bank(CGRect(x: 0, y: 0, width: 300, height: 1))
    s.banks = [b]
    // Exercise loose snow away from the packed patch under Maple.
    let loose = b.index(210)
    for _ in 0..<100 { b.land(loose) }
    precondition(b.heights[loose] <= 15)
    s.sweep(CGPoint(x: 210, y: 4), dx: 12)
    precondition(b.heights[loose] < 2 && s.flakes.contains(where: { $0.spray }))
    toggle()
    precondition(!w.isVisible && v.isPaused)
    toggle()
    precondition(w.isVisible && !v.isPaused)
    print(
      "PASS: live scene, click-through flag, occlusion, drift cap, sweep, pause/resume",
      s.flakes.count)
    testBall()
    testMotion()
  }

  func testMotion() {
    let sim = Snow(size: CGSize(width: 900, height: 700))
    func sample(_ x: CGFloat, _ y: CGFloat, _ time: Double) {
      sim.reconcile([Surface(id: 42, frame: CGRect(x: x, y: y, width: 420, height: 220))], at: time)
    }
    sample(50, 100, 1)
    let bank = sim.banks[1]
    bank.heights = bank.heights.map { _ in 5 }
    let profile = bank.heights
    sample(52, 98, 1.04)
    sample(54, 100, 1.08)
    precondition(sim.banks[1] === bank && bank.heights == profile && sim.flakes.isEmpty)
    precondition(bank.edge.minY == 320 && bank.node.position == bank.edge.origin)
    sample(94, 100, 1.12)
    sample(54, 100, 1.16)
    precondition(sim.flakes.contains { $0.source == 42 })
    precondition(bank.heights.contains { $0 > 0 } && bank.heights.contains { $0 < 5 })
    sim.reconcile([], at: 1.20)
    precondition(sim.banks.count == 1)
    let n = sim.flakes.count
    sim.reduced = true
    sample(50, 100, 1.24)
    sample(200, 80, 1.28)
    sim.reconcile([], at: 1.32)
    precondition(sim.flakes.count == n)
    print("PASS: slow carry in X/Y, strong impulse, closure, reduced motion")

    let cascade = Snow(size: CGSize(width: 900, height: 700))
    cascade.nextScan = 100
    cascade.banks = [Bank(CGRect(x: 100, y: 150, width: 300, height: 1), id: 55)]
    cascade.spawn(CGPoint(x: 240, y: 156))
    cascade.flakes[0].source = 44
    cascade.flakes[0].vy = -300
    cascade.update(1)
    precondition(cascade.flakes.filter { $0.generation == 1 && $0.source == 55 }.count == 5)
    print("PASS: localized secondary avalanche")
    testDisplayWindows()
  }

  private func testDisplayWindows() {
    let displays = zip(skies, overlays).compactMap { sky, overlay -> (CGDirectDisplayID, SnowScreenGeometry, Snow, NSWindow)? in
      guard let display = sky.displayID, let geometry = overlay.2.screenGeometry else { return nil }
      let frame = geometry.frame
      let window = NSWindow(
        contentRect: CGRect(x: frame.midX - 200, y: frame.midY - 80, width: 400, height: 160),
        styleMask: .titled, backing: .buffered, defer: false)
      window.title = "SendSnow · Drift Test"
      window.animationBehavior = .none
      window.orderFrontRegardless()
      return (display, geometry, overlay.2, window)
    }
    precondition(displays.count == overlays.count && !displays.isEmpty)

    func waitForWindowServer(_ receive: @escaping ([Surface]) -> Void) {
      let until = ProcessInfo.processInfo.systemUptime + 3
      func sampleWindow() {
        if let rows = WindowSnapshot.read(), displays.allSatisfy({ _, geometry, _, window in
          guard let row = rows.first(where: { $0.id == CGWindowID(window.windowNumber) }) else { return false }
          let expected = window.frame.offsetBy(dx: -geometry.frame.minX, dy: -geometry.frame.minY)
          let local = geometry.localFrame(row.frame)
          return abs(local.minX - expected.minX) < 1 && abs(local.minY - expected.minY) < 1
        }) {
          let ids = Set(displays.map { CGWindowID($0.3.windowNumber) })
          receive(rows.filter { ids.contains($0.id) })
          return
        }
        precondition(ProcessInfo.processInfo.systemUptime < until, "Drift test window geometry didn't arrive")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { sampleWindow() }
      }
      sampleWindow()
    }

    waitForWindowServer { rows in
      let banks = displays.map { display, geometry, scene, window in
        let id = CGWindowID(window.windowNumber)
        scene.scan(at: ProcessInfo.processInfo.systemUptime, info: rows)
        guard let bank = scene.banks.first(where: { $0.id == id }) else {
          fatalError("Missing bank on display \(display)")
        }
        bank.heights = bank.heights.map { _ in 4 }
        bank.dirty = true
        print("DISPLAY:", display, "frame", geometry.frame, "Quartz", geometry.quartzFrame, "scale", geometry.scale)
        return bank
      }

      let economy = self.home.economy
      self.home.economy = true
      self.updateSnow(editing: true)
      self.updateSnow(editing: false)
      self.home.economy = economy
      self.applicationDidChangeScreenParameters(Notification(name: NSApplication.didChangeScreenParametersNotification))
      self.spaceChanged()
      self.sleeping()
      precondition(self.overlays.allSatisfy { !$0.0.isVisible && $0.1.isPaused })
      self.waking()
      for (index, display) in displays.enumerated() {
        guard let current = self.skies.firstIndex(where: { $0.displayID == display.0 }) else {
          fatalError("Display lost during focus or workspace refresh")
        }
        let (window, view, scene) = self.overlays[current]
        precondition(scene === display.2 && view.scene === scene && window.ignoresMouseEvents)
        precondition(window.isVisible && scene.banks.contains(where: { $0 === banks[index] }))
      }
      print("PASS: display banks survive budget, screen notification, Space and sleep/wake callbacks")

      let probes = displays.map { _, geometry, _, _ in
        let probe = Snow(size: geometry.frame.size)
        probe.origin = geometry.frame.origin
        probe.screenGeometry = geometry
        probe.piles = true
        return probe
      }
      for probe in probes { probe.scan(at: 1, info: rows) }
      let floor = probes[0].banks.first
      let cover = Surface(id: CGWindowID.max - 1, frame: displays[0].1.quartzFrame)
      for probe in probes { probe.scan(at: 1.01, info: [cover] + rows, presentWindowIDs: Set(rows.map(\.id))) }
      precondition(probes[0].fullscreen && probes[0].banks.first === floor)
      precondition(probes.dropFirst().allSatisfy { !$0.fullscreen })
      for probe in probes { probe.scan(at: 1.02, info: rows) }
      precondition(probes.allSatisfy { !$0.fullscreen } && probes[0].banks.first === floor)
      print("PASS: screen-sized fullscreen fixture hides only its display and preserves floor bank")
      let (display, _, _, movingWindow) = displays[0]
      let id = CGWindowID(movingWindow.windowNumber)
      guard let original = probes[0].banks.first(where: { $0.id == id }) else {
        fatalError("Missing movement bank on display \(display)")
      }
      original.heights = original.heights.map { _ in 5 }
      if probes.count > 1 {
        let other = probes[1]
        other.neighboringBankSample = { [weak source = probes[0]] id, x, time in
          source?.localBankSample(for: id, windowX: x, at: time)
        }
      }
      let startY = original.edge.minY
      let start = movingWindow.frame.origin
      let offsets: [(CGFloat, CGFloat)] = [(0, -3), (0, -6), (0, -3), (14, -18), (0, 0)]
      func complete() {
        for (_, _, _, window) in displays { window.orderOut(nil) }
        self.quit()
      }

      func testCrossing() {
        guard probes.count > 1 else { complete(); return }
        let otherFrame = displays[1].1.frame
        let destination = CGPoint(x: otherFrame.minX + 80, y: otherFrame.midY - 80)
        movingWindow.setFrameOrigin(destination)
        waitForWindowServer { rows in
          probes[0].scan(at: 1.24, info: rows)
          probes[1].scan(at: 1.24, info: rows)
          precondition(!probes[0].banks.contains(where: { $0.id == id }))
          precondition(!probes[0].flakes.contains(where: { $0.source == id }))
          precondition(probes[1].banks.contains(where: { $0.id == id && $0.heights.contains { $0 > 0 } }))
          print("PASS: window server crossing between displays preserves window snow")
          complete()
        }
      }

      func move(_ step: Int) {
        guard step < offsets.count else {
          print("PASS: live Quartz frames carry bank on slow downward motion, reversal, diagonal move and return")
          testCrossing()
          return
        }
        let (dx, dy) = offsets[step]
        movingWindow.setFrameOrigin(CGPoint(x: start.x + dx, y: start.y + dy))
        waitForWindowServer { rows in
          probes[0].scan(at: 1.04 + Double(step) * 0.04, info: rows)
          precondition(probes[0].banks.contains(where: { $0 === original }))
          precondition(original.edge.minY == startY + dy && original.node.position == original.edge.origin)
          precondition(original.heights == original.heights.map { _ in 5 })
          move(step + 1)
        }
      }
      guard displays.count > 1, ProcessInfo.processInfo.environment["SENDSNOW_FOCUS_CHECK"] == "1"
      else { move(0); return }
      let priorApplication = NSWorkspace.shared.frontmostApplication
      NSApp.setActivationPolicy(.regular)
      NSApp.activate(ignoringOtherApps: true)
      func restoreFocus() { priorApplication?.activate() }

      func focus(_ index: Int) {
        guard index < displays.count else {
          restoreFocus()
          print("PASS: AppKit key window switches between physical displays with both banks intact")
          move(0)
          return
        }
        let (display, _, _, window) = displays[index]
        window.makeKeyAndOrderFront(nil)
        let deadline = ProcessInfo.processInfo.systemUptime + 1.5
        func confirmFocus() {
          let matches = NSApp.keyWindow === window && NSScreen.main?.snowDisplayID == display
          if !matches && ProcessInfo.processInfo.systemUptime < deadline {
            if NSApp.isActive { window.makeKeyAndOrderFront(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: confirmFocus)
            return
          }
          let banksIntact = displays.allSatisfy { _, _, scene, fixture in
            scene.banks.contains { $0.id == CGWindowID(fixture.windowNumber) && $0.heights.contains { $0 > 0 } }
          }
          if !matches || !banksIntact {
            fputs("Focus result: active \(NSApp.isActive), key \(String(describing: NSApp.keyWindow?.windowNumber)), expected \(window.windowNumber), display \(String(describing: NSScreen.main?.snowDisplayID)), expected \(display), banks \(banksIntact)\n", stderr)
            restoreFocus()
          }
          precondition(matches && banksIntact, "Key display or drift changed on focus")
          focus(index + 1)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13, execute: confirmFocus)
      }
      focus(0)
    }
  }
}
let app = NSApplication.shared
let delegate = Flurry()
app.delegate = delegate
app.run()
