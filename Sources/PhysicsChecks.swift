import Cocoa
import SpriteKit

extension Flurry {
  private func testScoopRouting() {
    guard let screen = NSScreen.screens.first else { return }
    let area = screen.visibleFrame
    let window = NSWindow(
      contentRect: CGRect(x: area.midX - 160, y: area.midY - 80, width: 320, height: 130),
      styleMask: .titled, backing: .buffered, defer: false)
    window.level = .floating
    window.orderFrontRegardless()
    let probe = Snow(size: screen.frame.size)
    probe.origin = screen.frame.origin
    probe.piles = true
    let grip = BallGrip.panel(for: screen, scene: probe, drift: true)
    defer {
      grip.orderOut(nil)
      window.orderOut(nil)
    }
    let edge = window.frame.offsetBy(dx: -probe.origin.x, dy: -probe.origin.y)
    let bank = Bank(CGRect(x: edge.minX + 12, y: edge.maxY, width: edge.width - 24, height: 1))
    probe.banks = [bank]
    precondition(probe.updateScoop(at: CGPoint(x: edge.midX, y: edge.maxY + 3), dragging: false))
    let snowPoint = CGPoint(x: window.frame.midX, y: window.frame.maxY + 3)
    let titlePoint = CGPoint(x: window.frame.midX, y: window.frame.maxY - 4)
    func hit(_ p: CGPoint) -> Int { NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0) }
    let until = Date().addingTimeInterval(0.35)
    while hit(snowPoint) != grip.windowNumber && Date() < until {
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    precondition(hit(snowPoint) == grip.windowNumber, "Scoop grip should be above snow")
    precondition(hit(titlePoint) == window.windowNumber, "The title bar should keep its clicks")
    print("PASS: WindowServer routes snow to Scoop and title bar to the window")
  }

  func testBall() {
    for fps in [12, 15, 60, 120] {
      let testScene = Snow(size: CGSize(width: 900, height: 700))
      let drift = Bank(CGRect(x: 100, y: 180, width: 120, height: 1), id: 76)
      drift.heights = drift.heights.map { _ in 0 }
      drift.heights[2] = 14
      testScene.banks = [drift]
      let fast = testScene.ball
      fast.home = CGPoint(x: 106, y: 207)
      fast.begin(fast.home, at: 0)
      fast.launch(CGVector(dx: 2300, dy: -75))
      fast.step(1.0 / Double(fps), in: testScene)
      precondition(fast.phase == .settling && fast.body.isHidden)
      precondition((109...110).contains(fast.body.position.x))
      precondition(testScene.flakes.contains { $0.source == 76 })
      fast.reset()
      fast.home = CGPoint(x: 875, y: 675)
      fast.begin(fast.home, at: 1)
      fast.launch(CGVector(dx: 1900, dy: 1100))
      fast.step(1.0 / Double(fps), in: testScene)
      precondition(fast.phase == .settling && abs(fast.body.position.x - 881) < 0.01)
      precondition((678...679).contains(fast.body.position.y))
    }
    print("PASS: narrow ridge and corner impacts at 12/15/60/120 fps")
    let sim = Snow(size: CGSize(width: 900, height: 700))
    let ledge = Bank(CGRect(x: 100, y: 180, width: 700, height: 1), id: 12)
    sim.banks = [ledge]
    let ball = sim.ball
    ball.home = CGPoint(x: 690, y: 65)
    ball.begin(ball.home, at: 1)
    ball.move(CGPoint(x: 450, y: 65), at: 1.4, in: sim)
    precondition(ball.radius > 30 && ball.phase == .held)
    ball.move(CGPoint(x: 450, y: 190), at: 1.5, in: sim)
    ball.release(CGPoint(x: 450, y: 255), at: 1.57, in: sim)
    precondition(ball.phase == .flying && ball.velocity.dy > 950)
    for _ in 0..<180 where ball.phase == .flying { ball.step(1.0 / 60, in: sim) }
    precondition(ball.phase == .settling && sim.flakes.contains { $0.source == 12 })
    ball.step(0.35, in: sim)
    precondition(ball.phase == .ready && ball.radius == 19)
    ball.begin(ball.home, at: 2)
    ball.move(CGPoint(x: 150, y: 550), at: 2.1, in: sim)
    ball.release(CGPoint(x: 150, y: 550), at: 2.5, in: sim)
    precondition(ball.velocity == .zero)
    ball.reset()
    ball.begin(ball.home, at: 3)
    ball.launch(CGVector(dx: 2200, dy: 80))
    for _ in 0..<9 { ball.step(1.0 / 60, in: sim) }
    precondition(ball.phase == .settling && ball.body.isHidden)
    ball.reset()
    ball.begin(ball.home, at: 5)
    ball.launch(CGVector(dx: 0, dy: 2250))
    for _ in 0..<90 where ball.phase == .flying { ball.step(1.0 / 60, in: sim) }
    precondition(ball.phase == .settling && ball.body.position.y >= 680)
    ball.reset()
    let mound = Bank(CGRect(x: 0, y: 100, width: 680, height: 1), id: 73)
    precondition(mound.heights.max()! - mound.heights.min()! > 3)
    for _ in 0..<50 { for i in mound.heights.indices { mound.land(i) } }
    precondition(mound.heights.max()! - mound.heights.min()! > 4)
    let old = ledge.heights
    ball.visible = false
    ball.scoop(CGPoint(x: 200, y: 180), at: 6, bank: ledge)
    let seed = ball.radius
    ball.move(CGPoint(x: 355, y: 180), at: 6.5, in: sim)
    precondition(ball.radius > seed && ledge.heights[ledge.index(245)] == 0)
    ball.reset()
    precondition(ledge.heights == old)
    ball.visible = true
    let grip = BallGrip(frame: .zero)
    let target = SnowSendTarget.frame(near: CGPoint(x: 200, y: 180),
        inside: CGRect(origin: .zero, size: sim.size))
    precondition(target.minX > 200 && target.maxX < sim.size.width)
    precondition(SnowSendTarget.caught(CGPoint(x: target.midX, y: target.midY), velocity: .zero, by: target))
    let approach = CGPoint(x: target.minX - 40, y: target.midY)
    precondition(SnowSendTarget.caught(approach, velocity: CGVector(dx: 800, dy: 0), by: target))
    precondition(!SnowSendTarget.caught(approach, velocity: CGVector(dx: -800, dy: 0), by: target))
    var sendDrags = 0
    var sendReleases = 0
    var sendEnds = 0
    sim.onDesktopSnow = { _, event in
      switch event {
      case .drag: sendDrags += 1
      case .release: sendReleases += 1; return true
      case .end: sendEnds += 1
      }
      return false
    }
    ball.scoop(CGPoint(x: 200, y: 181), at: 7, bank: ledge)
    ball.move(CGPoint(x: 340, y: 181), at: 7.4, in: sim)
    ball.release(CGPoint(x: 340, y: 181), at: 7.6, in: sim)
    precondition(ball.phase == .parked && ball.containsPacked(ball.body.position))
    precondition(sendDrags == 0 && sendReleases == 0)
    let original = ball.body.position
    ball.grabPacked(original, at: 8, grip: grip)
    ball.move(CGPoint(x: 400, y: original.y), at: 8.1, in: sim)
    ball.release(CGPoint(x: 400, y: original.y), at: 8.25, in: sim)
    precondition(ball.phase == .parked && ball.body.position.x == 400)
    precondition(sendDrags == 0 && sendReleases == 0)
    let moved = ball.body.position
    ball.grabPacked(moved, at: 9, grip: grip)
    ball.move(CGPoint(x: 477, y: moved.y), at: 9.2, in: sim)
    ball.cancel(in: sim)
    precondition(ball.phase == .parked && ball.body.position.x == moved.x)
    precondition(sendDrags == 0 && sendEnds == 0)
    ball.grabPacked(ball.body.position, at: 10, grip: grip)
    ball.step(0.25, in: sim)
    precondition(sendDrags == 0)
    ball.step(0.13, in: sim)
    precondition(sendDrags == 1)
    ball.release(CGPoint(x: 510, y: moved.y + 120), at: 10.4, in: sim)
    precondition(ball.phase == .parked && ball.waitingForMail && ball.body.position.x == moved.x)
    precondition(sendReleases == 1 && sendEnds == 1)
    ball.reset()
    print("PASS: pack without mail, reposition, cancel, hold to aim and reserve desktop snowball")
    if let screen = NSScreen.screens.first {
      let controller = DesktopSnowMail(model: home, openFriends: {})
      controller.testNoteHandoff(on: screen)
    }
    let popup = Surface(id: 2, frame: CGRect(x: 24, y: 300, width: 840, height: 360), pid: 20)
    let main = Surface(id: 1, frame: CGRect(x: 0, y: 0, width: 900, height: 700), pid: 20)
    let split = splitSurfaces([popup, main])
    precondition(split.windows.map(\.id) == [1] && split.popups == [popup.frame])
    let panelSurface = Surface(id: 3, frame: CGRect(x: -3, y: 0, width: 906, height: 666), pid: 20)
    let children = splitSurfaces([panelSurface, main])
    precondition(children.windows.map(\.id) == [1] && children.popups == [panelSurface.frame])
    let capped = Snow(size: CGSize(width: 1470, height: 956))
    let raised = Surface(id: 4, frame: CGRect(x: 0, y: 0, width: 1470, height: 923))
    let normal = Surface(id: 5, frame: CGRect(x: 50, y: 60, width: 850, height: 720))
    capped.reconcile([normal], at: 1, ceiling: 923)
    let prior = capped.banks.first { $0.id == normal.id }!
    capped.reconcile([raised, normal], at: 1.1, ceiling: 923)
    precondition(capped.banks.allSatisfy { $0.id == 0 } && prior.node.parent == nil)
    precondition(capped.frames[raised.id] != nil && capped.flakes.isEmpty)
    capped.reconcile([normal], at: 1.2, ceiling: 923)
    precondition(capped.banks.contains { $0.id == normal.id })
    print("PASS: full-width browser child, zoomed window, menu strip, restored ledge")
    let test = Gravity()
    test.tick(scene: sim, dt: 0.03, time: 1, lean: 1, lid: 117, bumps: 0)
    test.tick(scene: sim, dt: 0.03, time: 1.04, lean: 1, lid: 80, bumps: 0)
    precondition(test.speed == 0 && ledge.heights != old)
    for direction in [-1.0, 1.0] {
      let tilted = Snow(size: sim.size)
      let bank = Bank(CGRect(x: 100, y: 180, width: 360, height: 1), id: 12)
      tilted.banks = [bank]
      let quiet = tilted.gravity
      let untouched = bank.heights
      for i in 0..<120 {
        quiet.tick(
          scene: tilted, dt: 0.03, time: Double(i) * 0.03,
          lean: MotionSensors.normalizedTilt(i % 2 == 0 ? 0.07 : -0.07),
          lid: 117 + Double(i % 3), bumps: i)
      }
      precondition(bank.heights == untouched && tilted.flakes.isEmpty)
      // A single hard keystroke must not release the bank.
      quiet.tick(scene: tilted, dt: 0.03, time: 3.7, lean: direction, lid: 117, bumps: 121)
      quiet.tick(scene: tilted, dt: 0.03, time: 3.73, lean: 0, lid: 117, bumps: 121)
      precondition(bank.heights == untouched && tilted.flakes.isEmpty)

      // The bank is fixed to the window. Only loose snow should reach the downhill edge.
      let lean = MotionSensors.normalizedTilt(direction * 0.26)
      for i in 1...90 {
        tilted.last = 4 + Double(i) / 30
        quiet.tick(scene: tilted, dt: 1.0 / 30, time: tilted.last,
          lean: lean, lid: 117, bumps: 121)
      }
      precondition(bank.node.position == bank.edge.origin && bank.heights != untouched)
      precondition(tilted.flakes.contains {
        $0.source == bank.id && $0.grainArea > 0 && $0.vx * direction > 0
      })
      let cruising = abs(quiet.speed)
      for i in 1...60 {
        tilted.last = 7 + Double(i) / 30
        quiet.tick(scene: tilted, dt: 1.0 / 30, time: tilted.last,
          lean: 0, lid: 117, bumps: 121)
        if i == 1 { precondition(abs(quiet.speed) > 0 && abs(quiet.speed) < cruising) }
      }
      precondition(quiet.speed == 0)
      let settled = bank.heights
      for i in 1...30 {
        tilted.last = 9 + Double(i) / 30
        quiet.tick(scene: tilted, dt: 1.0 / 30, time: tilted.last,
          lean: 0, lid: 117, bumps: 121)
      }
      precondition(bank.heights == settled)
    }
    print("PASS: desk vibrations, isolated jolts, downhill spill in both directions, static heaps")
    print("PASS: screen shatter, scoop/roll/cancel, nested popup, tilt and lid")
    ball.reset()
    sim.banks.removeAll()
    ball.begin(ball.home, at: 4)
    ball.launch(.zero)
    for _ in 0..<90 { ball.step(1.0 / 30, in: sim) }
    precondition(ball.phase == .ready)
    print("PASS: packing, flick, collision, cooldown, stop, wall, floor")
    let panel = grips[0]
    let live = overlays[0].2.ball
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ t: Double) {
      let event = NSEvent.mouseEvent(
        with: type, location: CGPoint(x: x, y: y), modifierFlags: [], timestamp: t,
        windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
      panel.sendEvent(event)
    }
    mouse(.leftMouseDown, 25, 25, 1)
    mouse(.leftMouseDragged, -175, 25, 1.3)
    precondition(live.phase == .held && live.radius > 25)
    panel.sendEvent(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1.4,
        windowNumber: panel.windowNumber, context: nil, characters: "\u{1B}",
        charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)!)
    mouse(.leftMouseUp, -175, 25, 1.5)
    precondition(live.phase == .ready)
    mouse(.leftMouseDown, 25, 25, 2)
    mouse(.leftMouseDragged, -75, 125, 2.1)
    mouse(.leftMouseUp, -175, 225, 2.18)
    precondition(live.phase == .flying && live.velocity.dx < 0 && live.velocity.dy > 0)
    live.reset()
    toggleBall()
    precondition(!panel.isVisible)
    toggleBall()
    precondition(panel.isVisible)
    let scene = overlays[0].2
    let roof = Bank(CGRect(x: 100, y: 240, width: 480, height: 1), id: 80)
    scene.banks = [roof]
    let location = CGPoint(x: 180, y: 244)
    roof.heights[roof.index(180)] = 15
    precondition(scene.updateScoop(at: CGPoint(x: 180, y: 257), dragging: false))
    let strip = scene.scoopPanel!
    precondition(strip.isVisible && strip.frame.width < 60 && strip.frame.minY > scene.origin.y + 240)
    scene.popupRects = [CGRect(x: 165, y: 239, width: 30, height: 45)]
    precondition(!scene.updateScoop(at: location, dragging: false) && !strip.isVisible)
    scene.popupRects = []
    func directDrag(_ type: NSEvent.EventType, _ x: Double, _ y: Double, _ time: Double) {
      let point = strip.convertPoint(fromScreen: CGPoint(x: x + scene.origin.x, y: y + scene.origin.y))
      strip.sendEvent(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: time,
          windowNumber: strip.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1
        )!)
    }
    for i in 0..<3 {
      precondition(scene.updateScoop(at: CGPoint(x: 400, y: 243), dragging: false))
      directDrag(.leftMouseDown, 400, 243, 2.4 + Double(i) * 0.15)
      precondition(live.phase == .ready && live.body.isHidden)
      directDrag(.leftMouseUp, 400, 243, 2.5 + Double(i) * 0.15)
      precondition(scene.extras.stackHeight(near: 400, on: roof) == i + 1)
    }
    precondition(scene.updateScoop(at: location, dragging: false))
    directDrag(.leftMouseDown, 180, 244, 3)
    directDrag(.leftMouseDragged, 305, 254, 3.4)
    precondition(live.phase == .held && live.radius > 15 && roof.heights[roof.index(203)] == 0)
    // A forming ball throws locally without opening desktop mail.
    directDrag(.leftMouseUp, 220, 375, 3.46)
    precondition(live.phase == .flying && live.velocity.dy > 0)
    live.reset()
    scene.updateScoop(at: CGPoint(x: 180, y: 239), dragging: false)
    precondition(!strip.isVisible)
    print("PASS: AppKit clicks build 3 tiers without Shift, drag, throw, title bar clear")
    print("PASS: AppKit down/drag/Escape, release, hide and restore launcher")
    testScoopRouting()
    let playground = Snow(size: CGSize(width: 900, height: 700))
    let floor = Bank(CGRect(x: 0, y: 0, width: 900, height: 1))
    playground.banks = [floor]
    let man = playground.extras
    let projectile = playground.ball
    let handle = BallGrip(frame: .zero)
    func make(_ x: Double) {
      for r in [24.0, 19, 15] {
        man.place(at: CGPoint(x: x, y: 0), radius: r, on: floor, in: playground)
      }
    }
    make(300)
    make(560)
    let chest = CGPoint(x: 300, y: 50)
    precondition(man.figureRect(at: chest) != nil)
    projectile.pickup(chest, at: 1, in: playground, grip: handle)
    projectile.release(CGPoint(x: 312, y: 53), at: 1.02, in: playground)
    precondition(man.stackHeight(near: 300, on: floor) == 3 && projectile.phase == .ready)
    man.arm(at: chest, radius: 20)
    precondition(
      !man.hit(at: chest, radius: 20, in: playground, velocity: CGVector(dx: 750, dy: 0)))
    projectile.pickup(chest, at: 2, in: playground, grip: handle)
    projectile.move(CGPoint(x: 350, y: 60), at: 2.04, in: playground)
    projectile.release(CGPoint(x: 400, y: 65), at: 2.08, in: playground)
    precondition(projectile.phase == .flying)
    for _ in 0..<18 { projectile.step(1.0 / 60, in: playground) }
    precondition(
      man.stackHeight(near: 560, on: floor) == 0 && man.stackHeight(near: 300, on: floor) == 0)
    precondition(!playground.flakes.isEmpty)
    projectile.reset()
    make(560)
    projectile.begin(projectile.home, at: 3)
    projectile.move(CGPoint(x: 330, y: 60), at: 3.05, in: playground)
    projectile.release(CGPoint(x: 400, y: 60), at: 3.1, in: playground)
    for _ in 0..<18 { projectile.step(1.0 / 60, in: playground) }
    precondition(man.stackHeight(near: 560, on: floor) == 0)
    print(
      "PASS: short drag and placement protected, thrown snowman and snowball both break a separate target"
    )
  }
}
