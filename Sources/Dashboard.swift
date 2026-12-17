import SpriteKit
import SwiftUI

// Keep the active controls clear of both the snowfall and invisible scoop grips.
// As soon as another window takes focus, restore normal desktop ordering.
extension Flurry: NSWindowDelegate {
  func windowDidBecomeKey(_ notification: Notification) {
    guard let window = notification.object as? NSWindow, window === dashboard else { return }
    window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)
  }

  func windowDidResignKey(_ notification: Notification) {
    guard let window = notification.object as? NSWindow, window === dashboard else { return }
    window.level = .normal
  }
}

extension Flurry {
  func setupHome() {
    let bar = NSMenu()
    NSApp.mainMenu = bar
    let app = NSMenu()
    bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = app
    app.addItem(
      withTitle: "Quit SendSnow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
    )
    let edit = NSMenu(title: "Edit")
    bar.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
    for (action, key) in [
      ("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a"), ("Undo", "z"),
    ] {
      edit.addItem(
        withTitle: action,
        action: NSSelectorFromString(
          action == "Select All" ? "selectAll:" : action.lowercased() + ":"), keyEquivalent: key)
    }
    home.settings = { [weak self] in
      guard let self, !self.syncing else { return }
      self.prefs.set(self.home.piles, forKey: "piles")
      self.prefs.set(self.home.overApps, forKey: "overApps")
      self.prefs.set(self.home.economy, forKey: "economy")
      self.paused = self.home.paused
      self.refresh()
    }
    home.adjust = { [weak self] in
      guard let self, !self.syncing else { return }
      // A drag only touches the particle target. No panel or menu rebuild per tick.
      self.adjustIntensity()
      self.sliderSave?.cancel()
      let work = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.prefs.set(self.home.intensityPercent, forKey: "intensityPercent")
        self.rebuildMenu()
      }
      self.sliderSave = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }
    home.setFlag = { [weak self] key, value in
      guard let self else { return }
      self.prefs.set(value, forKey: key)
      self.showBall = self.prefs.bool(forKey: "corner")
      self.refresh()
    }
    weather.onChange = { [weak self] city, status in
      guard let self else { return }
      self.home.cityOverride = self.weather.density != nil
      self.home.cityStatus = status
      self.home.currentCity = city
      self.updateSnow()
    }
    home.city = { [weak self] in self?.weather.sync($0) }
    home.wallpaper = { [weak self] in self?.wallpapers.applyTheme($0) }
    home.clear = { [weak self] in self?.clearSnow() }
    home.wind = { [weak self] in self?.blow() }
    home.buildMan = { [weak self] in self?.buildMan() }
    home.prepareScoop = { [weak self] in
      guard let self else { return }
      self.enablePlay()
      if !self.prefs.bool(forKey: "directScoop") { self.home.setFlag("directScoop", true) }
    }
    home.updatePet = { [weak self] in
      self?.syncPet()
      self?.updateSnow()
    }
    home.showPlay = { [weak self] in self?.animateMaple(feeding: false) }
    home.showPetting = { [weak self] in self?.petMapleOnDesktop() }
    home.showMeal = { [weak self] in self?.animateMaple(feeding: true) }
    home.arrival = { [weak self] in self?.deliver($0, $1, $2) }
    home.localTrial = { [weak self] in self?.deliver("Preview", $0, $1, preview: true) }
    if !CommandLine.arguments.contains("--background") { openHome() }
    if !home.manuallyOffline { home.discover() }
  }

  func enablePlay() {
    if !home.overApps { home.overApps = true }
    if !home.piles { home.piles = true }
    if paused { toggle() }
  }

  @objc func dismissControls() {
    desktopSnowMail.dismiss()
    mapleMenu.dismiss()
    if controls?.isVisible == true { controls?.dismiss() }
    controls = nil
  }

  @objc func statusClick(_ button: NSStatusBarButton) {
    notch.close()
    let wasOpen = controls?.isVisible == true
    dismissControls()
    if NSApp.currentEvent?.type == .rightMouseUp {
      menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 3), in: button)
    } else if !wasOpen {
      let panel = QuickSnow(
        model: home,
        open: { [weak self] in self?.show($0) },
        clear: { [weak self] in self?.clearSnow() },
        quit: { [weak self] in self?.quit() })
      let pointer = NSApp.currentEvent?.type == .leftMouseUp ? NSEvent.mouseLocation : nil
      controls = QuickPanel(button: button, controls: panel, pointer: pointer)
      controls?.present()
    }
  }

  func show(_ page: SnowPage) {
    dismissControls()
    home.page = page
    openHome()
  }
  func syncHome() {
    syncing = true
    defer { syncing = false }
    if home.paused != paused { home.paused = paused }
    let piles = prefs.bool(forKey: "piles")
    if home.piles != piles { home.piles = piles }
    for key in ["motion", "tree", "directScoop", "invert", "bumps", "notch", "corner"] {
      let value = prefs.bool(forKey: key)
      if home.flags[key] != value { home.flags[key] = value }
    }
    syncPet()
  }
  private func animateMaple(feeding: Bool) {
    guard !paused && !sleepingNow && !home.pet.isEmpty else { return }
    for (window, _, scene) in overlays where window.isVisible {
      guard let cat = scene.childNode(withName: "companion") as? PetSprite else { continue }
      if feeding { cat.feed() } else { cat.celebrate() }
    }
    for sky in skies where sky.visible {
      if feeding { sky.feed() } else { sky.play() }
    }
  }
  private func petMapleOnDesktop() {
    guard !paused && !sleepingNow && !home.pet.isEmpty else { return }
    for (window, _, scene) in overlays where window.isVisible && !scene.fullscreen {
      scene.maple?.pet()
    }
    for sky in skies where sky.visible { sky.pet() }
  }
  func syncPet(primaryDisplay: CGDirectDisplayID = CGMainDisplayID()) {
    // NSScreen.main follows the key window. Maple follows the primary display
    // selected in macOS, even while the user is working on another display.
    for (sky, (_, _, scene)) in zip(skies, overlays) {
      let name = sky.displayID == primaryDisplay ? home.pet : ""
      sky.setPet(name)
      let old = scene.childNode(withName: "companion")
      if old?.userData?["kind"] as? String == name || (old == nil && name.isEmpty) { continue }
      scene.maple = nil
      old?.removeFromParent()
      guard !name.isEmpty else { continue }
      let pet = PetSprite(name: name)
      pet.name = "companion"
      pet.userData = ["kind": name]
      pet.position = CGPoint(x: 110, y: 0)
      pet.zPosition = 15
      scene.addChild(pet)
      scene.maple = pet
    }
  }
  @objc func openHome() {
    if dashboard == nil {
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: Studio.size),
        styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
        defer: false)
      window.title = "SendSnow"
      window.titleVisibility = .hidden
      window.titlebarAppearsTransparent = true
      window.isMovableByWindowBackground = true
      window.appearance = NSAppearance(named: .darkAqua)
      window.backgroundColor = NSColor(srgbRed: 0.145, green: 0.088, blue: 0.165, alpha: 1)
      window.isReleasedWhenClosed = false
      window.delegate = self
      let host = NSHostingView(rootView: Home(model: home))
      // Full-size content already includes the transparent title bar.
      host.sizingOptions = []
      window.contentView = host
      window.setFrame(NSRect(origin: .zero, size: Studio.size), display: false)
      window.center()
      dashboard = window
    }
    NSApp.activate(ignoringOtherApps: true)
    dashboard?.makeKeyAndOrderFront(nil)
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    openHome()
    return true
  }
}

extension Flurry {
  private func testQuickPanel() {
    guard let button = item.button, let bar = button.window, let screen = bar.screen else {
      fatalError("Missing menu bar button")
    }
    let anchor = bar.convertToScreen(button.convert(button.bounds, to: nil))
    for pass in 0...1 {
      statusClick(button)
      guard let panel = controls, panel.isVisible, let content = panel.contentView else {
        fatalError("Missing quick controls")
      }
      content.layoutSubtreeIfNeeded()
      let rect = panel.frame
      precondition(screen.visibleFrame.contains(rect) && rect.maxY <= screen.visibleFrame.maxY - 5)
      precondition(rect.size == content.bounds.size)
      if pass == 0 {
        print("PASS: status button", anchor, "panel", rect, "visible", screen.visibleFrame)
        statusClick(button)
      } else {
        panel.cancelOperation(nil)
      }
      precondition(!panel.isVisible)
    }
    dismissControls()
    print("PASS: quick controls reopen and dismiss")
  }

  func testPresentation() {
    testQuickPanel()
    guard let primaryIndex = skies.firstIndex(where: { $0.displayID == CGMainDisplayID() })
    else { fatalError("Missing primary display") }
    let (window, view, scene) = overlays[primaryIndex]
    // Exercise both compositing paths, the desktop level, intensity and pause.
    let sky = skies[primaryIndex]
    home.pet = ""
    syncPet()
    home.piles = false
    updateSnow()
    precondition(!window.isVisible && view.scene == nil && !grips[primaryIndex].isVisible)
    precondition(sky.visible && sky.isAbove && sky.animated && sky.particleCount > 0)
    let baseline = sky.particleCount
    home.intensityPercent = 100
    adjustIntensity()
    precondition(sky.visible && sky.isAbove && sky.particleCount > baseline)
    home.overApps = false
    updateSnow()
    precondition(sky.visible && !sky.isAbove && sky.particleCount > baseline)
    home.intensityPercent = 0
    adjustIntensity()
    precondition(!sky.visible && sky.particleCount == 0)
    home.pet = "Maple"
    syncPet()
    updateSnow()
    precondition(sky.visible && !sky.animated && sky.particleCount == 0 && maplePointerTimer != nil)
    for i in skies.indices where i != primaryIndex {
      precondition(!skies[i].visible)
    }
    animateMaple(feeding: true)
    paused = true
    updateSnow()
    home.intensityPercent = 45
    adjustIntensity()
    precondition(!sky.visible)
    paused = false
    home.intensityPercent = 50
    home.overApps = true
    home.piles = true
    updateSnow()
    precondition(
      window.isVisible && view.scene === scene && !sky.visible && maplePointerTimer != nil)
    print("PASS: compositor, no grips, desktop level, intensity, return to SpriteKit")
    print("NOTCH:", NSScreen.screens.contains { $0.safeAreaInsets.top > 0 })

    precondition(scene.childNode(withName: "companion") is PetSprite)
    precondition(overlays.filter { $0.2.maple != nil }.count == 1)
    if let secondary = skies.firstIndex(where: { $0.displayID != nil && $0.displayID != sky.displayID }),
      let display = skies[secondary].displayID
    {
      syncPet(primaryDisplay: display)
      precondition(overlays[secondary].2.maple != nil && scene.maple == nil)
      precondition(overlays.filter { $0.2.maple != nil }.count == 1)
      syncPet()
      precondition(overlays[secondary].2.maple == nil && scene.maple != nil)
    }
    print("PASS: Maple stays on the primary display in both snow modes")
    for part in MaplePart.allCases { precondition(part.image != nil) }
    animateMaple(feeding: false)
    print("PASS: Maple assets, mealtime on an idle desktop and interactive play")
    if let screen = window.screen {
      let controller = MapleMenu(model: home, openRoom: {})
      controller.testPointerRouting(on: screen)
    }
    let panel = NSHostingView(rootView: Home(model: home))
    panel.frame = NSRect(x: 0, y: 0, width: 944, height: 608)
    panel.layoutSubtreeIfNeeded()
    let bitmap = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)!
    panel.cacheDisplay(in: panel.bounds, to: bitmap)
    let directory = URL(fileURLWithPath: NSTemporaryDirectory())
    let preview = directory.appendingPathComponent("SendSnow-home.png")
    try! bitmap.representation(using: .png, properties: [:])!.write(to: preview)
    print("PASS: home", preview.path)
    scene.receiveGift(
      from: "Maya", note: "Wish you were here. Let’s build a snowman together! ♥", pet: "Maple")
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) {
      let gift = scene.childNode(withName: "incomingGift")!
      let card = gift.children.first!
      let rep = NSBitmapImageRep(cgImage: view.texture(from: card)!.cgImage())
      let file = directory.appendingPathComponent("SendSnow-letter.png")
      try! rep.representation(using: .png, properties: [:])!.write(to: file)
      print("PASS: delivery", file.path)
      gift.removeFromParent()
      self.test()
    }
  }
}
