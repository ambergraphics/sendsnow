import Cocoa
import SwiftUI

struct MapleDesktopTarget {
  let paws: CGPoint
  let window: NSWindow
  let facingLeft: Bool
  let pause: () -> Void
  let pickUp: () -> CGPoint?
  let carry: (CGPoint) -> Void
  let putDown: () -> Void

  func clamp(_ point: CGPoint) -> CGPoint {
    let frame = window.frame
    let inset = min(45, frame.width / 2)
    let availableTop = min(frame.maxY, window.screen?.visibleFrame.maxY ?? frame.maxY)
    let top = max(frame.minY, availableTop - 78)
    return CGPoint(
      x: max(frame.minX + inset, min(frame.maxX - inset, point.x)),
      y: max(frame.minY - 1.5, min(top, point.y)))
  }

  // Two adjoining bands follow the visible body and head. Keep the window
  // outside the head's band available to the app underneath.
  var hitRects: [CGRect] {
    [
      CGRect(x: -35, y: 1, width: 68, height: 39),
      CGRect(x: -13, y: 40, width: 52, height: 31),
    ].map { rect in
      let x = paws.x.rounded() + (facingLeft ? -rect.maxX : rect.minX)
      let frame = CGRect(x: x, y: paws.y.rounded() + rect.minY, width: rect.width, height: rect.height)
      return frame.intersection(window.frame)
    }
  }
}

struct MapleMenuPlacement {
  static let size = CGSize(width: 212, height: 194)

  static func frame(paws: CGPoint, visible: CGRect) -> CGRect {
    let area = visible.insetBy(dx: 8, dy: 8)
    guard area.width >= size.width, area.height >= size.height else { return .zero }
    let left = min(max(paws.x - size.width / 2, area.minX), area.maxX - size.width)
    let above = paws.y + 79
    let base = above + size.height <= area.maxY ? above : paws.y - 8 - size.height
    let bottom = min(max(base, area.minY), area.maxY - size.height)
    return CGRect(origin: CGPoint(x: left.rounded(), y: bottom.rounded()), size: size)
  }
}

private enum MaplePointerEvent {
  case down(CGPoint)
  case drag(CGPoint)
  case up(CGPoint, withinHandle: Bool)
}

private final class MapleHitView: NSView {
  let handle: (MaplePointerEvent) -> Void

  init(handle: @escaping (MaplePointerEvent) -> Void) {
    self.handle = handle
    super.init(frame: .zero)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

  override func draw(_ dirtyRect: NSRect) {
    // Match the near-transparent surface used for the snow grip. No decoration.
    NSColor.black.withAlphaComponent(0.012).setFill()
    bounds.fill()
  }

  override func mouseDown(with event: NSEvent) {
    guard let window else { return }
    handle(.down(window.convertPoint(toScreen: event.locationInWindow)))
  }

  override func mouseDragged(with event: NSEvent) {
    guard let window else { return }
    handle(.drag(window.convertPoint(toScreen: event.locationInWindow)))
  }

  override func mouseUp(with event: NSEvent) {
    guard let window else { return }
    handle(.up(
      window.convertPoint(toScreen: event.locationInWindow),
      withinHandle: bounds.contains(convert(event.locationInWindow, from: nil))))
  }
}

private final class MapleHitPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  init(handle: @escaping (MaplePointerEvent) -> Void) {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    isOpaque = false
    hasShadow = false
    hidesOnDeactivate = false
    isMovable = false
    backgroundColor = .clear
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    contentView = MapleHitView(handle: handle)
  }

  func align(to anchor: NSWindow, frame: CGRect) {
    guard !frame.isNull && !frame.isEmpty else { orderOut(nil); return }
    let reorder = !isVisible || level != anchor.level
    if self.frame != frame { setFrame(frame, display: true) }
    if level != anchor.level { level = anchor.level }
    if reorder { order(.above, relativeTo: anchor.windowNumber) }
  }
}

private struct MapleCareMenu: View {
  @ObservedObject var model: SnowHome
  let close: () -> Void
  let open: () -> Void

  var body: some View {
    VStack(spacing: 1) {
      HStack(spacing: 8) {
        Studio.art("Maple", 27)
        Text("Maple").font(.system(size: 16, weight: .semibold, design: .rounded))
        Spacer(minLength: 0)
        Button(action: close) {
          Image(systemName: "xmark")
            .font(.system(size: 10, weight: .semibold))
            .frame(width: 24, height: 24)
            .foregroundStyle(Studio.frost)
            .background(.white.opacity(0.08), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close Maple menu")
      }
      .padding(.leading, 7).padding(.trailing, 4)
      .frame(height: 32)
      Divider().opacity(0.45).padding(.horizontal, 7).padding(.vertical, 3)
      row("Feed Maple", "MapleBowl", action: model.feed).disabled(model.eating)
      row("Pet Maple", "MapleHeart", action: model.petMaple).disabled(model.eating)
      row("Play with Maple", "MapleYarn", action: model.play).disabled(model.eating)
      Button(action: open) {
        HStack {
          Text("Open Maple").font(.system(size: 12, weight: .medium, design: .rounded))
          Spacer()
          Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(Studio.frost)
        .padding(.horizontal, 10)
        .frame(height: 27)
        .contentShape(Rectangle())
      }
      .buttonStyle(SnowPress())
    }
    .padding(9)
    .frame(width: MapleMenuPlacement.size.width, height: MapleMenuPlacement.size.height)
    .foregroundStyle(.white)
    .environment(\.colorScheme, .dark)
    .background {
      let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
      shape.fill(
        LinearGradient(colors: [Color(red: 0.39, green: 0.17, blue: 0.22), Studio.plum],
                       startPoint: .topLeading, endPoint: .bottomTrailing))
      shape.strokeBorder(.white.opacity(0.18))
    }
  }

  private func row(_ title: String, _ asset: String, action: @escaping () -> Void) -> some View {
    Button {
      close()
      action()
    } label: {
      HStack(spacing: 10) {
        Studio.art(asset, 23)
        Text(title).font(.system(size: 13, weight: .medium, design: .rounded))
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 9)
      .frame(height: 33)
      .contentShape(Rectangle())
    }
    .buttonStyle(SnowPress())
  }
}

private final class MapleCarePanel: NSPanel {
  var escape: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  override func cancelOperation(_ sender: Any?) { escape?() }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 { escape?() } else { super.keyDown(with: event) }
  }

  init(frame: CGRect) {
    super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    hidesOnDeactivate = false
    isMovable = false
    level = .popUpMenu
    appearance = NSAppearance(named: .darkAqua)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
  }
}

final class MapleMenu {
  private struct Entry {
    var target: MapleDesktopTarget
    let handles: [MapleHitPanel]
  }

  private struct Pickup {
    let id: ObjectIdentifier
    let start: CGPoint
    let offset: CGVector
    var dragged = false
  }

  private let model: SnowHome
  private let openRoom: () -> Void
  private var entries = [ObjectIdentifier: Entry]()
  private var panel: MapleCarePanel?
  private var activeID: ObjectIdentifier?
  private var pickup: Pickup?
  private var outsideClick: Any?
  private var localClick: Any?

  init(model: SnowHome, openRoom: @escaping () -> Void) {
    self.model = model
    self.openRoom = openRoom
  }

  func track(_ targets: [MapleDesktopTarget]) {
    let active = Set(targets.map { ObjectIdentifier($0.window) })
    for id in Array(entries.keys) where !active.contains(id) {
      if activeID == id { dismiss() }
      if pickup?.id == id { endPickup() }
      entries.removeValue(forKey: id)?.handles.forEach { $0.orderOut(nil) }
    }
    for target in targets {
      let rects = target.hitRects
      let id = ObjectIdentifier(target.window)
      if entries[id] == nil {
        entries[id] = Entry(target: target, handles: rects.map { _ in
          MapleHitPanel { [weak self] event in self?.handle(event, at: id) }
        })
      } else {
        entries[id]?.target = target
      }
      // Keep the hit window in place while AppKit routes drag and mouse-up to it.
      if pickup?.id != id, let entry = entries[id] {
        for (window, frame) in zip(entry.handles, rects) {
          window.align(to: target.window, frame: frame)
        }
      }
      if activeID == id { target.pause() }
    }
  }

  private func handle(_ event: MaplePointerEvent, at id: ObjectIdentifier) {
    switch event {
    case .down(let point):
      endPickup()
      guard let paws = entries[id]?.target.pickUp() else { return }
      pickup = Pickup(id: id, start: point, offset: CGVector(dx: paws.x - point.x, dy: paws.y - point.y))
    case .drag(let point):
      drag(to: point, at: id)
    case .up(let point, let withinHandle):
      guard pickup?.id == id else { return }
      drag(to: point, at: id)
      let wasDragged = pickup?.dragged == true
      endPickup()
      if withinHandle && !wasDragged { present(at: id) }
    }
  }

  private func drag(to point: CGPoint, at id: ObjectIdentifier) {
    guard var pickup, pickup.id == id, let target = entries[id]?.target else { return }
    if !pickup.dragged {
      guard hypot(point.x - pickup.start.x, point.y - pickup.start.y) >= 5 else { return }
      dismiss()
      pickup.dragged = true
      self.pickup = pickup
      NSCursor.closedHand.push()
    }
    target.carry(target.clamp(CGPoint(x: point.x + pickup.offset.dx, y: point.y + pickup.offset.dy)))
  }

  private func endPickup() {
    guard let pickup else { return }
    self.pickup = nil
    entries[pickup.id]?.target.putDown()
    if pickup.dragged { NSCursor.pop() }
  }

  private func present(at id: ObjectIdentifier) {
    if activeID == id { dismiss(); return }
    guard let target = entries[id]?.target,
          let screen = target.window.screen ?? NSScreen.screens.first(where: { $0.frame.contains(target.paws) }) else { return }
    let frame = MapleMenuPlacement.frame(paws: target.paws, visible: screen.visibleFrame)
    guard !frame.isEmpty else { return }
    dismiss()
    target.pause()
    let window = MapleCarePanel(frame: frame)
    window.escape = { [weak self] in self?.dismiss() }
    let host = NSHostingView(rootView: MapleCareMenu(model: model, close: { [weak self] in
      self?.dismiss()
    }, open: { [weak self] in
      self?.dismiss()
      self?.openRoom()
    }))
    host.sizingOptions = []
    host.frame = CGRect(origin: .zero, size: frame.size)
    window.contentView = host
    panel = window
    activeID = id
    window.makeKeyAndOrderFront(nil)

    let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    // Global mouse monitors require no accessibility permission. Keep the
    // observer alive only while the menu is visible and never consume clicks.
    outsideClick = NSEvent.addGlobalMonitorForEvents(matching: buttons) { [weak self] _ in
      self?.dismiss()
    }
    localClick = NSEvent.addLocalMonitorForEvents(matching: buttons) { [weak self] event in
      guard let self, event.window !== self.panel else { return event }
      if self.entries[id]?.handles.contains(where: { event.window === $0 }) != true {
        self.dismiss()
      }
      return event
    }
  }

  func testPointerRouting(on screen: NSScreen) {
    let area = screen.visibleFrame
    let gameWindow = NSWindow(
      contentRect: CGRect(x: area.midX - 100, y: area.midY - 75, width: 200, height: 150),
      styleMask: [.borderless], backing: .buffered, defer: false)
    gameWindow.isReleasedWhenClosed = false
    gameWindow.backgroundColor = NSColor(srgbRed: 0.19, green: 0.10, blue: 0.18, alpha: 1)
    gameWindow.level = .popUpMenu
    gameWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    gameWindow.orderFrontRegardless()
    defer {
      track([])
      gameWindow.orderOut(nil)
    }
    let paws = CGPoint(x: area.midX, y: area.midY - 40)
    let id = ObjectIdentifier(gameWindow)
    var pauses = 0
    var pickups = 0
    var drops = 0
    var carried: CGPoint?
    func sample(facingLeft: Bool) -> MapleDesktopTarget {
      MapleDesktopTarget(
        paws: paws, window: gameWindow, facingLeft: facingLeft,
        pause: { pauses += 1 },
        pickUp: { pickups += 1; return paws },
        carry: { carried = $0 },
        putDown: { drops += 1 })
    }
    // Ask WindowServer which window a real mouse-down would target at these
    // points, then send a click to the resolved handle to inspect the menu.
    track([sample(facingLeft: false)])
    guard let handles = entries[id]?.handles else { preconditionFailure("Missing Maple handles") }
    let front = CGPoint(x: paws.x + 25, y: paws.y + 52)
    let back = CGPoint(x: paws.x - 25, y: paws.y + 52)
    func hit(_ p: CGPoint) -> Int { NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0) }
    func expectHits(head: CGPoint, background: CGPoint) {
      let expectedHead = handles[1].windowNumber
      let expectedBackground = gameWindow.windowNumber
      let deadline = Date().addingTimeInterval(0.8)
      while Date() < deadline {
        if hit(head) == expectedHead && hit(background) == expectedBackground { return }
        RunLoop.main.run(until: Date().addingTimeInterval(0.025))
      }
      preconditionFailure("Maple pointer routing: head \(hit(head))/\(expectedHead), background \(hit(background))/\(expectedBackground), handle \(handles[1].frame)")
    }
    expectHits(head: front, background: back)
    precondition(!handles[1].isKeyWindow)
    track([sample(facingLeft: true)])
    expectHits(head: back, background: front)
    let head = handles[1]
    let hitView = head.contentView as! MapleHitView
    func event(_ type: NSEvent.EventType, at point: CGPoint) -> NSEvent {
      NSEvent.mouseEvent(
        with: type, location: head.convertPoint(fromScreen: point), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: head.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    }
    func tap() {
      hitView.mouseDown(with: event(.leftMouseDown, at: back))
      hitView.mouseUp(with: event(.leftMouseUp, at: back))
    }
    tap()
    precondition(panel?.isVisible == true && pauses == 1 && pickups == 1 && drops == 1)
    if let frame = panel?.frame { precondition(area.contains(frame)) }
    panel?.cancelOperation(nil)
    precondition(panel == nil)
    let jitter = CGPoint(x: back.x + 2, y: back.y + 2)
    hitView.mouseDown(with: event(.leftMouseDown, at: back))
    hitView.mouseDragged(with: event(.leftMouseDragged, at: jitter))
    precondition(carried == nil && panel == nil)
    let destination = CGPoint(x: back.x + 35, y: back.y + 8)
    hitView.mouseDragged(with: event(.leftMouseDragged, at: destination))
    precondition(carried == CGPoint(x: paws.x + 35, y: paws.y + 8))
    let far = CGPoint(x: area.maxX + 500, y: area.maxY + 500)
    hitView.mouseUp(with: event(.leftMouseUp, at: far))
    precondition(carried == sample(facingLeft: true).clamp(far))
    precondition(panel == nil && drops == 2)
    tap()
    precondition(panel?.isVisible == true)
    track([])
    precondition(panel == nil && handles.allSatisfy { !$0.isVisible })
    for x in [area.minX, area.maxX] {
      for y in [area.minY, area.maxY] {
        let frame = MapleMenuPlacement.frame(paws: CGPoint(x: x, y: y), visible: area)
        precondition(!frame.isEmpty && area.contains(frame))
      }
    }
    print("PASS: Maple click routing, drag threshold, cursor offset, screen bounds, menu and Escape")
  }

  func dismiss() {
    if let outsideClick { NSEvent.removeMonitor(outsideClick) }
    if let localClick { NSEvent.removeMonitor(localClick) }
    outsideClick = nil
    localClick = nil
    panel?.orderOut(nil)
    panel = nil
    activeID = nil
  }
}

extension Flurry {
  func updateMapleMenu() {
    guard !home.pet.isEmpty && !paused && !sleepingNow else {
      mapleMenu.track([])
      return
    }
    var targets = [MapleDesktopTarget]()
    let pointer = NSEvent.mouseLocation
    for sky in skies where sky.visible {
      sky.trackMaple(pointer)
      if let paws = sky.mapleScreenPoint {
        targets.append(MapleDesktopTarget(
          paws: paws, window: sky.mapleAnchorWindow, facingLeft: sky.mapleFacingLeft,
          pause: { [weak sky] in sky?.pauseMapleWander() },
          pickUp: { [weak sky] in sky?.pickUpMaple() },
          carry: { [weak sky] in sky?.carryMaple(to: $0) },
          putDown: { [weak sky] in sky?.putDownMaple() }))
      }
    }
    for (window, _, scene) in overlays where window.isVisible && !scene.fullscreen {
      if let cat = scene.maple, !cat.isHidden {
        let paws = CGPoint(x: scene.origin.x + cat.position.x, y: scene.origin.y + cat.position.y)
        targets.append(MapleDesktopTarget(
          paws: paws, window: window, facingLeft: cat.xScale < 0,
          pause: { [weak scene] in scene?.pauseMapleWander() },
          pickUp: { [weak scene] in scene?.pickUpMaple() },
          carry: { [weak scene] in scene?.carryMaple(to: $0) },
          putDown: { [weak scene] in scene?.putDownMaple() }))
      }
    }
    mapleMenu.track(targets)
  }

  func refreshMapleMenuTracking() {
    let active = !home.pet.isEmpty && !paused && !sleepingNow
      && (skies.contains(where: \.visible) || overlays.contains(where: { $0.0.isVisible }))
    if active && maplePointerTimer == nil {
      let timer = Timer(timeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
        self?.updateMapleMenu()
      }
      timer.tolerance = 0.012
      RunLoop.main.add(timer, forMode: .common)
      maplePointerTimer = timer
    } else if !active {
      maplePointerTimer?.invalidate()
      maplePointerTimer = nil
    }
    updateMapleMenu()
  }
}
