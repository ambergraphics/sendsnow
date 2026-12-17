import AppKit
import SpriteKit

final class SnowLab: NSObject, NSApplicationDelegate, NSWindowDelegate {
  struct Display {
    let overlay: SnowOverlay
    let grip: GripPanel
  }

  private(set) var displays = [CGDirectDisplayID: Display]()
  private(set) var fixtures = [NSWindow]()
  private(set) var translucentPanel: NSPanel?
  private let sensors = MotionSensors()
  private var density = 62
  private var snowmanSkin: SnowmanSkin?
  private var economy = false
  private var nextWindowNumber = 1
  private var motionTimer: Timer?
  private var lastWindowMotion = 0.0
  private var trackedWindow: NSWindow?
  private var lastTrackedFrame: CGRect?
  private var pendingGeometry = false
  private let sendPreview = LabSendPreview()
  private let finderTrace = FinderTrace()
  let checking = CommandLine.arguments.contains("--check")

  func applicationDidFinishLaunching(_ notification: Notification) {
    installMenu()
    WindowSnapshot.shared.tracksWindowDisappearance = true
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(
      self, selector: #selector(spaceChanged),
      name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    workspace.addObserver(
      self, selector: #selector(applicationHidden(_:)),
      name: NSWorkspace.didHideApplicationNotification, object: nil)
    workspace.addObserver(
      self, selector: #selector(sleeping),
      name: NSWorkspace.willSleepNotification, object: nil)
    workspace.addObserver(
      self, selector: #selector(waking),
      name: NSWorkspace.didWakeNotification, object: nil)
    rebuildDisplays()
    if !checking && finderTrace?.baseline != true { WindowSnapshot.shared.startExternalDragMonitoring() }
    for screen in NSScreen.screens.prefix(2) { addFixture(on: screen) }
    if fixtures.count == 1, let screen = NSScreen.screens.first { addFixture(on: screen) }
    if checking {
      Task { @MainActor in await self.checkLiveWindows() }
    } else {
      NSApp.activate(ignoringOtherApps: true)
      fixtures.first?.makeKeyAndOrderFront(nil)
    }
  }

  func applicationDidChangeScreenParameters(_ notification: Notification) {
    WindowSnapshot.shared.preserveAcrossSpaceChange()
    rebuildDisplays()
  }
  func applicationWillTerminate(_ notification: Notification) {
    WindowSnapshot.shared.stopExternalDragMonitoring()
    sensors.stop()
  }

  private func rebuildDisplays() {
    var old = displays
    var next = [CGDirectDisplayID: Display]()
    for screen in NSScreen.screens {
      guard let id = screen.snowDisplayID else { continue }
      let geometry = SnowScreenGeometry(screen, displayID: id)
      let display: Display
      if let current = old.removeValue(forKey: id) {
        display = current
        let overlay = display.overlay
        if overlay.scene.screenGeometry != geometry {
          overlay.scene.origin = geometry.frame.origin
          overlay.scene.size = geometry.frame.size
          overlay.scene.screenGeometry = geometry
          overlay.scene.seenGeometry = -1
          overlay.window.setFrame(geometry.frame, display: false)
          overlay.scene.scoopPanel?.orderOut(nil)
        }
        let visible = screen.visibleFrame
        display.grip.setFrameOrigin(CGPoint(x: visible.maxX - 78, y: visible.minY + 24))
        overlay.scene.ball.home = CGPoint(
          x: display.grip.frame.midX - geometry.frame.minX,
          y: display.grip.frame.midY - geometry.frame.minY)
      } else {
        let overlay = SnowOverlay(geometry)
        let scene = overlay.scene
        if !checking && finderTrace?.baseline != true {
          scene.windowTrackingFPS = min(75, max(60, screen.maximumFramesPerSecond))
        }
        if let finderTrace {
          scene.windowPresentationTrace = { finderTrace.record($0, display: id) }
        }
        scene.neighboringBankSample = { [weak self] window, x, time in
          guard let self else { return nil }
          return self.displays.compactMap { other, display in
            other == id ? nil : display.overlay.scene.localBankSample(for: window, windowX: x, at: time)
          }.max { $0.recordedAt < $1.recordedAt }
        }
        scene.intensityPercent = density
        scene.extras.snowmanSkin = snowmanSkin
        scene.lightOverlay = economy
        scene.gravity.experimentalCapFall = true
        scene.ball.stacksPackedBalls = true
        scene.smoothTopEdge = true
        scene.smoothWindowCaps = true
        scene.reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        scene.windowFrameOverrides = { [weak self] in self?.fixtureFramesInQuartz() ?? [:] }
        scene.onDesktopSnow = { [weak self, weak scene] ball, gesture in
          guard let self, let scene,
                let screen = NSScreen.screens.first(where: { $0.snowDisplayID == id })
          else { return false }
          return self.sendPreview.handle(gesture, for: ball, origin: scene.origin, screen: screen)
        }
        if !checking && CGDisplayIsBuiltin(id) != 0 { scene.sensors = sensors }
        let grip = BallGrip.panel(for: screen, scene: scene)
        let scoop = BallGrip.panel(for: screen, scene: scene, drift: true)
        if let handle = scoop.contentView as? BallGrip {
          handle.showsScoopCapsule = true
          handle.toolTip = "Drag along the snow to roll a ball."
          handle.setAccessibilityLabel("Roll a snowball")
        }
        display = Display(overlay: overlay, grip: grip)
        overlay.view.presentScene(scene)
        overlay.window.orderFrontRegardless()
        scene.ball.visible = false
      }
      next[id] = display
    }
    for display in old.values {
      display.overlay.scene.scoopPanel?.orderOut(nil)
      display.grip.orderOut(nil)
      display.overlay.view.presentScene(nil)
      display.overlay.window.orderOut(nil)
    }
    displays = next
    if !checking && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { sensors.start() }
    refreshGeometry()
  }

  @objc private func refreshGeometry() {
    WindowSnapshot.shared.invalidate()
    for display in displays.values {
      display.overlay.scene.lastScan = 0
      display.overlay.scene.nextScan = 0
      display.overlay.scene.seenGeometry = -1
    }
  }

  @objc private func spaceChanged() {
    WindowSnapshot.shared.preserveAcrossSpaceChange()
    refreshGeometry()
  }

  @objc private func applicationHidden(_ event: Notification) {
    guard let app = event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
    WindowSnapshot.shared.applicationHidden(app.processIdentifier)
  }

  @objc private func sleeping() {
    sendPreview.dismiss()
    sensors.stop()
    for display in displays.values {
      display.overlay.view.isPaused = true
      display.overlay.scene.scoopPanel?.orderOut(nil)
      display.grip.orderOut(nil)
    }
  }

  @objc private func waking() {
    WindowSnapshot.shared.preserveAcrossSpaceChange()
    rebuildDisplays()
    for display in displays.values {
      display.overlay.view.isPaused = false
    }
  }

  private func installMenu() {
    let bar = NSMenu()
    let appItem = NSMenuItem()
    let app = NSMenu(title: "Snow Lab")
    app.addItem(withTitle: "Quit Snow Lab", action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q")
    appItem.submenu = app
    bar.addItem(appItem)

    let labItem = NSMenuItem()
    let menu = NSMenu(title: "Snow")
    func add(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
      let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
      item.target = self
      return item
    }
    _ = add("New Test Window", #selector(newFixture), "n")
    _ = add("Show Translucent Panel", #selector(togglePanel(_:)), "p")
    _ = add("Build Snowman", #selector(buildSnowmanFromMenu), "b")
    let skinItem = NSMenuItem(title: "Snowman Skin", action: nil, keyEquivalent: "")
    let skins = NSMenu(title: "Snowman Skin")
    let randomSkin = skins.addItem(withTitle: "Random", action: #selector(selectSnowmanSkin(_:)),
                                   keyEquivalent: "")
    randomSkin.target = self
    randomSkin.tag = -1
    randomSkin.state = snowmanSkin == nil ? .on : .off
    skins.addItem(.separator())
    for skin in SnowmanSkin.allCases {
      let item = skins.addItem(withTitle: skin.title, action: #selector(selectSnowmanSkin(_:)),
                               keyEquivalent: "")
      item.target = self
      item.tag = skin.rawValue
      item.state = skin == snowmanSkin ? .on : .off
    }
    skinItem.submenu = skins
    menu.addItem(skinItem)
    _ = add("Stack Test Windows", #selector(stackTestWindows), "l")
    menu.addItem(.separator())
    _ = add("Reset Snow", #selector(resetSnow), "r")
    _ = add("Use Less Power", #selector(toggleEconomy(_:)), "e")
    let densityItem = NSMenuItem(title: "Density", action: nil, keyEquivalent: "")
    let densityMenu = NSMenu(title: "Density")
    for percent in [25, 62, 100] {
      let item = densityMenu.addItem(withTitle: "\(percent)%", action: #selector(setDensity(_:)),
                                     keyEquivalent: "")
      item.tag = percent
      item.target = self
      item.state = percent == density ? .on : .off
    }
    densityItem.submenu = densityMenu
    menu.addItem(densityItem)
    labItem.submenu = menu
    bar.addItem(labItem)
    NSApp.mainMenu = bar
  }

  @objc private func newFixture() {
    if let screen = NSScreen.main { addFixture(on: screen) }
    fixtures.last?.makeKeyAndOrderFront(nil)
  }

  @objc private func buildSnowmanFromMenu() {
    let active = NSApp.keyWindow.flatMap { window in fixtures.first { $0 === window } }
    guard let window = active ?? fixtures.first(where: { $0.isVisible && !$0.isMiniaturized })
    else { return }
    buildSnowman(on: window)
  }

  func buildSnowman(on window: NSWindow) {
    let windowID = CGWindowID(window.windowNumber)
    WindowSnapshot.shared.synchronize()
    let roofs = displays.values.flatMap { display in
      let scene = display.overlay.scene
      return scene.banks.filter {
        $0.id == windowID && $0.edge.width >= 115 && $0.edge.maxY < scene.size.height - 110
      }.map { (scene, $0) }
    }
    if let (scene, roof) = roofs.max(by: { $0.1.edge.width < $1.1.edge.width }) {
      scene.extras.buildSnowman(on: roof, in: scene)
    }
  }

  @objc private func stackTestWindows() {
    guard let screen = NSApp.keyWindow?.screen ?? NSScreen.main else { return }
    var pair = Array(fixtures.filter {
      $0.screen?.snowDisplayID == screen.snowDisplayID && $0.isVisible && !$0.isMiniaturized
    }.prefix(2))
    for _ in pair.count..<2 {
      addFixture(on: screen)
      if let last = fixtures.last { pair.append(last) }
    }
    let area = screen.visibleFrame
    let width = min(460, area.width - 80)
    let height = min(178, area.height * 0.25)
    let center = area.midY - 30
    pair[1].setFrame(
      CGRect(x: area.midX - width / 2 - 20, y: center - height - 23, width: width + 40, height: height),
      display: true)
    pair[0].setFrame(
      CGRect(x: area.midX - width / 2, y: center + 23, width: width, height: height),
      display: true)
    pair[1].orderFrontRegardless()
    pair[0].makeKeyAndOrderFront(nil)
  }

  private func addFixture(on screen: NSScreen) {
    let area = screen.visibleFrame
    let size = CGSize(width: min(460, area.width * 0.48), height: min(230, area.height * 0.42))
    let origin = CGPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2)
    let window = FixtureWindow(
      contentRect: CGRect(origin: origin, size: size),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    let offset = fixtures.contains { $0.screen?.snowDisplayID == screen.snowDisplayID } ? 68.0 : 0
    window.setFrameOrigin(CGPoint(x: origin.x + offset, y: origin.y - offset))
    window.title = "Snow Test Window \(nextWindowNumber)"
    nextWindowNumber += 1
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.onDragStarted = { [weak self, weak window] in
      guard let self, let window else { return }
      self.observeWindowMotion(Notification(name: NSWindow.willMoveNotification, object: window))
      WindowSnapshot.shared.synchronize()
    }
    window.onDragCancelled = { [weak self] in self?.refreshGeometry() }
    window.onMiniaturize = { [weak self, weak window] in
      guard let self, let window else { return false }
      return self.dropSnow(from: window)
    }
    window.standardWindowButton(.miniaturizeButton)?.target = window
    window.standardWindowButton(.miniaturizeButton)?.action = #selector(NSWindow.performMiniaturize(_:))
    window.orderFrontRegardless()
    fixtures.append(window)
  }

  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    dropSnow(from: window)
    fixtures.removeAll { $0 === window }
  }

  func windowWillMiniaturize(_ notification: Notification) {
    if let window = notification.object as? NSWindow { dropSnow(from: window) }
  }

  func windowDidDeminiaturize(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    let id = CGWindowID(window.windowNumber)
    for display in displays.values {
      display.overlay.scene.dismissedWindowIDs.remove(id)
      display.overlay.scene.seenSnapshot = -1
    }
    refreshGeometry()
  }

  @discardableResult
  private func dropSnow(from window: NSWindow) -> Bool {
    let id = CGWindowID(window.windowNumber)
    var released = false
    for display in displays.values {
      if display.overlay.scene.dismissWindow(id) { released = true }
    }
    if trackedWindow === window { endWindowMotion() }
    refreshGeometry()
    return released
  }

  func windowWillMove(_ notification: Notification) { observeWindowMotion(notification) }
  func windowDidMove(_ notification: Notification) {
    observeWindowMotion(notification)
    guard let window = notification.object as? NSWindow, trackedWindow === window,
          !pendingGeometry else { return }
    pendingGeometry = true
    // Collect coalesced AppKit move events and update all attached roof pieces
    // before waiting for a SpriteKit callback on either display.
    DispatchQueue.main.async { [weak self] in
      self?.pendingGeometry = false
      WindowSnapshot.shared.synchronize()
    }
  }

  private func observeWindowMotion(_ notification: Notification) {
    guard let window = notification.object as? NSWindow, fixtures.contains(where: { $0 === window })
    else { return }
    let frame = window.frame
    let swept = trackedWindow === window ? lastTrackedFrame?.union(frame) ?? frame : frame
    trackedWindow = window
    lastTrackedFrame = frame
    lastWindowMotion = ProcessInfo.processInfo.systemUptime
    for display in displays.values {
      display.overlay.scene.trackWindowMotion(swept.intersects(display.overlay.window.frame))
    }
    if motionTimer == nil {
      let timer = Timer(timeInterval: 0.06, repeats: true) { [weak self] _ in
        guard let self, (self.trackedWindow as? FixtureWindow)?.isDraggingTitleBar != true,
              ProcessInfo.processInfo.systemUptime - self.lastWindowMotion > 0.15 else { return }
        self.endWindowMotion()
      }
      motionTimer = timer
      RunLoop.main.add(timer, forMode: .common)
    }
  }

  private func endWindowMotion() {
    motionTimer?.invalidate()
    motionTimer = nil
    trackedWindow = nil
    lastTrackedFrame = nil
    for display in displays.values { display.overlay.scene.trackWindowMotion(false) }
  }

  private func fixtureFramesInQuartz() -> [CGWindowID: CGRect] {
    guard let top = NSScreen.screens.first?.frame.maxY else { return [:] }
    var frames = [CGWindowID: CGRect]()
    for window in fixtures where window.isVisible && !window.isMiniaturized {
      let frame = window.frame
      frames[CGWindowID(window.windowNumber)] = CGRect(
        x: frame.minX, y: top - frame.maxY, width: frame.width, height: frame.height)
    }
    return frames
  }

  @objc func togglePanel(_ item: NSMenuItem) {
    if let panel = translucentPanel {
      panel.orderOut(nil)
      translucentPanel = nil
      item.state = .off
      return
    }
    guard let fixture = NSApp.keyWindow.flatMap({ w in fixtures.first { $0 === w } })
      ?? fixtures.first else { return }
    let frame = CGRect(x: fixture.frame.midX - 140, y: fixture.frame.maxY - 38, width: 280, height: 100)
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.65)
    panel.alphaValue = 0.62
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.orderFrontRegardless()
    translucentPanel = panel
    item.state = .on
  }

  @objc private func resetSnow() {
    for display in displays.values {
      let scene = display.overlay.scene
      scene.clearSnow()
      for bank in scene.banks {
        bank.heights = bank.peaks.map { $0 * 0.66 }
        bank.dirty = true
        bank.redraw()
      }
    }
  }

  @objc func toggleEconomy(_ item: NSMenuItem) {
    economy.toggle()
    item.state = economy ? .on : .off
    for display in displays.values { display.overlay.scene.lightOverlay = economy }
  }

  @objc private func setDensity(_ selected: NSMenuItem) {
    density = selected.tag
    for item in selected.menu?.items ?? [] { item.state = item === selected ? .on : .off }
    for display in displays.values { display.overlay.scene.intensityPercent = density }
  }

  @objc private func selectSnowmanSkin(_ selected: NSMenuItem) {
    let skin = SnowmanSkin(rawValue: selected.tag)
    snowmanSkin = skin
    for item in selected.menu?.items ?? [] { item.state = item === selected ? .on : .off }
    for display in displays.values { display.overlay.scene.extras.snowmanSkin = skin }
  }
}

let lab = SnowLab()
NSApplication.shared.setActivationPolicy(lab.checking ? .accessory : .regular)
NSApplication.shared.delegate = lab
NSApplication.shared.run()
