import AppKit
import SpriteKit

extension SnowLab {
  @MainActor
  func checkLiveWindows() async {
    try? await Task.sleep(nanoseconds: 400_000_000)
    checkWindowDrifts()
    checkWindowFallLanding()
    checkWindowSnapshotFixtures()
    checkBallGestures()
    checkCapFall()
    checkTopEdge()
    checkSmoothCapEdges()

    func fail(_ message: String) -> Never {
      FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
      exit(1)
    }

    func require(_ condition: Bool, _ message: String) {
      if !condition { fail(message) }
    }
    require(!displays.isEmpty && displays.values.allSatisfy { $0.overlay.scene.gravity.experimentalCapFall },
            "The lab did not enable the cap-fall experiment")

    func waitFor(_ description: @autoclosure () -> String, _ predicate: () -> Bool) async {
      let deadline = Date().addingTimeInterval(3)
      while !predicate() {
        if Date() >= deadline {
          fail(description())
        }
        try? await Task.sleep(nanoseconds: 12_000_000)
      }
    }

    guard let fixture = fixtures.first, let initialDisplay = fixture.screen?.snowDisplayID,
      let original = displays[initialDisplay]?.overlay else { fail("No visible fixture and display") }
    let id = CGWindowID(fixture.windowNumber)

    NSApp.activate(ignoringOtherApps: true)
    fixture.makeKeyAndOrderFront(nil)
    for window in fixtures { window.orderFrontRegardless() }
    fixture.orderFrontRegardless()
    func bank(in overlay: SnowOverlay) -> Bank? {
      overlay.scene.banks.filter { $0.id == id }.max { $0.edge.width < $1.edge.width }
    }
    await waitFor("Live AppKit test window has no bank") { bank(in: original) != nil }
    let initialBank = bank(in: original)!
    require(original.view.scene === original.scene && original.window.ignoresMouseEvents,
            "The live overlay does not pass clicks through")
    require(displays.values.allSatisfy { !$0.grip.isVisible && !$0.overlay.scene.ball.visible },
            "The lab still presents a permanent corner snowball")
    let stackScene = original.scene
    guard let scoopPanel = stackScene.scoopPanel, let scoop = scoopPanel.contentView as? BallGrip
    else { fail("The live window has no snow input panel") }
    func scoopEvent(_ type: NSEvent.EventType, at p: CGPoint, time: Double) {
      let location = scoopPanel.convertPoint(fromScreen: CGPoint(
        x: p.x + stackScene.origin.x, y: p.y + stackScene.origin.y))
      guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
        timestamp: time, windowNumber: scoopPanel.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1) else { fail("Could not construct a snow gesture") }
      switch type {
      case .leftMouseDown: scoop.mouseDown(with: event)
      case .leftMouseDragged: scoop.mouseDragged(with: event)
      case .leftMouseUp: scoop.mouseUp(with: event)
      default: fail("Unexpected snow gesture")
      }
    }
    func verifyStack(on surface: Bank, span: CGFloat, label: String) {
      let originalProfile = surface.heights
      surface.heights = originalProfile.map { _ in 5 }
      let stackX = surface.edge.minX + span * 0.24
      let rollY = surface.edge.minY + 4
      var parked = [CGPoint]()
      for (index, fraction) in [0.24, 0.55, 0.86].enumerated() {
        let end = CGPoint(x: surface.edge.minX + span * fraction, y: rollY)
        let start = CGPoint(x: end.x - 42, y: rollY)
        let time = 30 + Double(index)
        require(stackScene.updateScoop(at: start, dragging: false), "Could not start a roll on the \(label)")
        scoopEvent(.leftMouseDown, at: start, time: time)
        scoopEvent(.leftMouseDragged, at: end, time: time + 0.15)
        scoopEvent(.leftMouseUp, at: end, time: time + 0.16)
        require(stackScene.ball.phase == .parked, "A rolled ball did not stay on the \(label)")
        parked.append(stackScene.ball.body.position)
      }
      require(parked.allSatisfy { stackScene.ball.packedBall(at: $0) != nil },
              "The \(label) did not retain all three rolled balls")
      let bottomRadius = stackScene.ball.packedBall(at: parked[0])!.radius
      var topY = parked[0].y + bottomRadius
      for index in 1...2 {
        let time = 34 + Double(index)
        let start = parked[index]
        require(stackScene.updateScoop(at: start, dragging: false), "Could not reach a parked live ball")
        scoopEvent(.leftMouseDown, at: start, time: time)
        require(stackScene.ball.phase == .held, "Could not lift a parked live ball")
        let drop = CGPoint(x: stackX + 5, y: topY + stackScene.ball.radius + 8)
        scoopEvent(.leftMouseDragged, at: CGPoint(x: start.x, y: drop.y + 40), time: time + 0.16)
        scoopEvent(.leftMouseDragged, at: CGPoint(x: drop.x, y: drop.y + 26), time: time + 0.33)
        scoopEvent(.leftMouseUp, at: drop, time: time + 0.415)
        require(stackScene.extras.stackHeight(near: stackX, on: surface) == index + 1,
                "Lowering a ball did not add tier \(index + 1) on the \(label)")
        guard let figure = stackScene.children.first(where: { $0.name == "snowman" }),
              let head = figure.childNode(withName: "head") as? SKSpriteNode
        else { fail("The live stack did not draw its upper tier") }
        topY = figure.position.y + head.position.y + head.size.height / 3.6
      }
      stackScene.clearSnow()
      surface.heights = originalProfile
      surface.redraw()
      scoopPanel.orderOut(nil)
      fixture.makeKeyAndOrderFront(nil)
      print("PASS: rolled three balls on the \(label), lifted two, and placed them directly on the first")
    }
    verifyStack(on: initialBank, span: initialBank.edge.width, label: "live AppKit window")
    guard let floorBank = stackScene.banks.first(where: { $0.id == 0 })
    else { fail("The live display has no floor snow") }
    verifyStack(on: floorBank, span: min(440, floorBank.edge.width), label: "bottom of the display")

    let before = displays.mapValues { $0.overlay.scene }
    let toggle = NSMenuItem()
    toggleEconomy(toggle)
    for (displayID, scene) in before {
      require(displays[displayID]?.overlay.scene === scene && scene.lightOverlay,
              "Changing economy replaced the scene on \(displayID)")
    }
    applicationDidChangeScreenParameters(Notification(name: NSApplication.didChangeScreenParametersNotification))
    for (displayID, scene) in before {
      require(displays[displayID]?.overlay.scene === scene,
              "A display refresh replaced the scene on \(displayID)")
    }
    require(bank(in: original) === initialBank, "A display refresh replaced the drift")
    await waitFor("Economy simulation did not settle to 15 Hz") {
      original.scene.frameLimit <= 15
    }
    print("PASS: live compositor, all display scenes and original drift survive economy and display refresh")

    let panelToggle = NSMenuItem()
    togglePanel(panelToggle)
    let panel = translucentPanel!
    let panelID = CGWindowID(panel.windowNumber)
    await waitFor("Test panel never reached WindowServer") {
      WindowSnapshot.allWindowIDs()?.contains(panelID) == true
    }
    require(WindowSnapshot.read()?.contains(where: { $0.id == panelID }) == false,
            "Quartz accepted the translucent panel as an eligible surface")
    let titlePoint = CGPoint(x: fixture.frame.midX, y: fixture.frame.maxY - 5)
    await waitFor("Title bar did not receive clicks under translucent panel") {
      NSWindow.windowNumber(at: titlePoint, belowWindowWithWindowNumber: 0) == fixture.windowNumber
    }
    togglePanel(panelToggle)
    print("PASS: translucent AppKit panel filtered and click continues to the real title bar")

    let handleScene = original.scene
    let handleBank = bank(in: original)!
    let handleX = handleBank.edge.midX
    let sampleX = handleBank.index(handleX)
    let oldHeights = handleBank.heights
    handleBank.heights = oldHeights.indices.map { index in
      index == sampleX ? 14 : 8 + min(3, max(-3, CGFloat(index - sampleX) * 0.6))
    }
    let snowPoint = CGPoint(x: handleX, y: handleBank.edge.minY + 6)
    let approachPoint = CGPoint(x: handleX, y: handleBank.edge.minY + 29)
    guard let scoop = handleScene.scoopPanel, let capsule = scoop.contentView as? BallGrip
    else { fail("The snow handle is missing") }
    require(!handleScene.updateScoop(at: approachPoint, dragging: false)
      && scoop.isVisible && scoop.ignoresMouseEvents, "The approaching handle intercepted input above the snow")
    require(handleScene.updateScoop(at: snowPoint, dragging: false)
      && !scoop.ignoresMouseEvents && capsule.showsScoopCapsule, "The capsule did not arm over the snow")
    let leftOnBank = scoop.frame.minX - handleScene.origin.x - handleBank.edge.minX
    guard let curve = capsule.scoopCapsulePath(on: handleBank, leftOnBank: leftOnBank)
    else { fail("The snow handle did not fit over the crest") }
    let curveFrame = curve.boundingBoxOfPath
    require(curveFrame.width == 40 && curveFrame.height > 0.5 && curveFrame.height < 7
      && capsule.bounds.contains(curveFrame.insetBy(dx: -3.5, dy: -3.5)),
      "The handle did not curve gently within its input panel")
    var centerY: CGFloat = 0
    var startY: CGFloat = 0
    curve.applyWithBlock { item in
      let segment = item.pointee
      if segment.type == .moveToPoint { startY = segment.points[0].y }
      if segment.type == .addQuadCurveToPoint {
        centerY = (startY + 2 * segment.points[0].y + segment.points[1].y) / 4
      }
    }
    let crest = handleBank.surface(leftOnBank + curveFrame.midX) - 1
    require(centerY - 3.5 - crest >= 3.99, "The curved handle touched the center bump")
    let capsulePoint = CGPoint(x: scoop.frame.minX - handleScene.origin.x + curveFrame.midX,
                               y: scoop.frame.minY - handleScene.origin.y + centerY)
    require(handleScene.updateScoop(at: capsulePoint, dragging: false)
      && !scoop.ignoresMouseEvents, "The raised handle could not be grabbed")
    let windowPoint = scoop.convertPoint(fromScreen: CGPoint(
      x: capsulePoint.x + handleScene.origin.x, y: capsulePoint.y + handleScene.origin.y))
    guard let press = NSEvent.mouseEvent(
      with: .leftMouseDown, location: windowPoint, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: scoop.windowNumber,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    else { fail("Could not create a handle press") }
    capsule.mouseDown(with: press)
    require(capsule.isWaitingForScoopDrag, "Pressing the raised handle did not arm a roll")
    capsule.cancelScoopPress()
    _ = handleScene.updateScoop(at: snowPoint, dragging: true)
    handleBank.heights = oldHeights
    require(!scoop.isVisible, "The snow handle captured input during a window drag")
    print("PASS: a curved gray handle clears an uneven crest and captures input only on snow or the handle")

    let start = fixture.frame.origin
    let grab = CGPoint(x: fixture.frame.midX + 30, y: fixture.frame.maxY - 12)
    func titleEvent(_ type: NSEvent.EventType, dx: CGFloat = 0, dy: CGFloat = 0,
                    anchor: CGPoint? = nil) {
      let point = anchor ?? grab
      let screenPoint = CGPoint(x: point.x + dx, y: point.y + dy)
      guard let event = NSEvent.mouseEvent(
        with: type, location: fixture.convertPoint(fromScreen: screenPoint), modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: fixture.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
      else { fail("Could not construct a title-bar event") }
      fixture.sendEvent(event)
    }

    titleEvent(.leftMouseDown)
    let movements: [(CGFloat, CGFloat)] = [(0, -3), (0, -7), (0, -2), (36, -52), (0, 0)]
    for (dx, dy) in movements {
      titleEvent(.leftMouseDragged, dx: dx, dy: dy)
      require(fixture.frame.origin == CGPoint(x: start.x + dx, y: start.y + dy),
              "The title-bar drag event did not move the fixture")
      let expected = fixture.frame.offsetBy(dx: -original.scene.origin.x, dy: -original.scene.origin.y)
      func movementFailure() -> String {
        let last = original.scene.frames[id]
        let current = bank(in: original)
        return "Window \(id) expected \(expected), sampled \(String(describing: last)), "
          + "edge \(String(describing: current?.edge)), node \(String(describing: current?.node.position))"
      }
      await waitFor(movementFailure()) {
        guard let b = bank(in: original), let sampled = original.scene.frames[id] else { return false }
        return abs(sampled.minX - expected.minX) < 1 && abs(sampled.maxY - expected.maxY) < 1
          && b.edge.minY == sampled.maxY && b.node.position == b.edge.origin
      }
      if dy == -3 {
        require(original.view.preferredFramesPerSecond == 60,
                "The moving fixture did not raise the presentation rate")
        require(original.scene.lightOverlay && original.scene.frameLimit <= 15,
                "Moving the fixture also raised the economy simulation rate")
      }
    }
    titleEvent(.leftMouseUp)
    await waitFor("Economy presentation did not resume after the window stopped") {
      original.view.preferredFramesPerSecond <= 15
    }
    print("PASS: title-bar down/drag/up, downward movement, reversal and return use one edge and bank")

    let topScene = original.scene
    let ceiling = topScene.screenGeometry!.ceiling
    let nearTop = CGPoint(x: start.x, y: topScene.origin.y + ceiling - fixture.frame.height - 4)
    fixture.setFrameOrigin(nearTop)
    await waitFor("A real window below the menu strip lost its snow cap") {
      guard let roof = bank(in: original), let shape = roof.node.path else { return false }
      let drawnHeight = shape.boundingBoxOfPath.height
      return abs(roof.edge.minY - (ceiling - 4)) < 0.1
        && !roof.node.isHidden && roof.node.alpha > 0 && drawnHeight > 0 && drawnHeight <= 4.01
    }
    fixture.setFrameOrigin(start)
    await waitFor("Returning from the menu strip did not restore the window bank") {
      bank(in: original)?.edge.minY == fixture.frame.maxY - topScene.origin.y
    }
    print("PASS: live AppKit window retains a clipped cap in the final 4 pt below the menu strip")

    let hideScene = original.scene
    let hiddenBank = bank(in: original)!
    hideScene.clearSnow()
    hiddenBank.heights = hiddenBank.heights.map { _ in 5 }
    let hideAt = ProcessInfo.processInfo.systemUptime
    fixture.orderOut(nil)
    await waitFor("Order-out hid the roof without releasing any snow") {
      bank(in: original) == nil && hideScene.flakes.contains { $0.source == id && $0.grainArea > 0 }
    }
    let hiddenClumps = hideScene.flakes.filter { $0.source == id && $0.grainArea > 0 }
    require(hiddenClumps.allSatisfy { $0.vy < 0 }, "A hidden window did not release downward clumps")
    require(WindowSnapshot.allWindowIDs()?.contains(id) == true, "The order-out fixture was closed")
    print(String(format: "PASS: WindowServer hides a still-existing window; snow falls in %.1f ms",
                 (ProcessInfo.processInfo.systemUptime - hideAt) * 1000))
    fixture.makeKeyAndOrderFront(nil)
    await waitFor("The shown window did not regain a roof") { bank(in: original) != nil }

    let fadingBank = bank(in: original)!
    hideScene.clearSnow()
    fadingBank.heights = fadingBank.heights.map { _ in 5 }
    let fadeAt = ProcessInfo.processInfo.systemUptime
    fixture.alphaValue = 0.6
    await waitFor("An on-screen animation surface lost its roof without releasing snow") {
      bank(in: original) == nil && hideScene.flakes.contains { $0.source == id && $0.isWindowFall }
    }
    let visibleDuringFade = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
      as? [[String: Any]]
    require(visibleDuringFade?.contains { $0[kCGWindowNumber as String] as? CGWindowID == id } == true,
            "The fading fixture did not retain its on-screen Quartz ID")
    print(String(format: "PASS: a still-listed fading window releases its previous roof in %.1f ms",
                 (ProcessInfo.processInfo.systemUptime - fadeAt) * 1000))
    fixture.alphaValue = 1
    await waitFor("The restored window did not regain a roof after fading") { bank(in: original) != nil }

    let dropScene = original.scene
    dropScene.clearSnow()
    let dropRoof = bank(in: original)!
    dropRoof.heights = dropRoof.peaks.map { $0 * 0.8 }
    let point = CGPoint(x: dropRoof.edge.midX, y: dropRoof.edge.minY + 4)
    let startTime = ProcessInfo.processInfo.systemUptime
    dropScene.ball.scoop(point, at: startTime, bank: dropRoof)
    dropScene.ball.release(point, at: startTime + 0.1, in: dropScene)
    require(dropScene.ball.phase == .parked, "Building the test snowball did not leave it on the roof")
    let resting = dropScene.ball.body.position
    titleEvent(.leftMouseDown)
    let moveAt = ProcessInfo.processInfo.systemUptime
    titleEvent(.leftMouseDragged, dx: 2, dy: -2)
    await waitFor("A small native title-bar move did not immediately dislodge the snowball") {
      dropScene.ball.isDroppingFromWindow && dropScene.ball.body.position.y < resting.y
    }
    let fallDelay = (ProcessInfo.processInfo.systemUptime - moveAt) * 1000
    require(dropScene.ball.body.position.x == resting.x && original.view.preferredFramesPerSecond == 60,
            "The released snowball followed the moving window or lost its presentation rate")
    titleEvent(.leftMouseUp, dx: 2, dy: -2)
    await waitFor("The dropped snowball did not compress at contact") {
      dropScene.ball.phase == .settling && !dropScene.ball.body.isHidden && dropScene.ball.body.yScale < 0.8
    }
    await waitFor("The dropped snowball did not break on impact") {
      dropScene.ball.phase == .settling && dropScene.ball.body.isHidden
        && dropScene.flakes.contains { $0.grainArea > 0 && $0.canLandOnSource }
    }
    fixture.setFrameOrigin(start)
    print(String(format: "PASS: native 2 pt title-bar move releases the ball in %.1f ms; contact compresses it before it disappears into fragments",
                 fallDelay))

    func verifyRelease(in overlay: SnowOverlay, display: CGDirectDisplayID) async {
      fixture.makeKeyAndOrderFront(nil)
      try? await Task.sleep(nanoseconds: 360_000_000)
      await waitFor("Missing an exposed snowman-sized roof on display \(display)") {
        bank(in: overlay).map { $0.edge.width >= 115 } == true
      }
      let attached = bank(in: overlay)!
      overlay.scene.clearSnow()
      attached.heights = attached.peaks.map { $0 * 0.9 }
      attached.dirty = true
      buildSnowman(on: fixture)
      let figure = overlay.scene.children.first { $0.name == "snowman" }
      require(figure != nil, "No snowman on display \(display), roof \(attached.edge), window \(fixture.frame)")
      let roof = attached.edge.minY + overlay.scene.origin.y
      let anchor = CGPoint(x: fixture.frame.midX + 30, y: fixture.frame.maxY - 12)
      titleEvent(.leftMouseDown, anchor: anchor)
      let started = ProcessInfo.processInfo.systemUptime
      titleEvent(.leftMouseDragged, dy: -60, anchor: anchor)
      var grains = [Flake]()
      func releaseFailure() -> String {
        "No grains released on display \(display); roof \(roof) → "
          + "\(String(describing: bank(in: overlay)?.edge.minY)), "
          + "cooldown \(String(describing: overlay.scene.nextWindowShake[id])), "
          + "budget \(overlay.scene.remainingGrainBudget)"
      }
      await waitFor(releaseFailure()) {
        grains = overlay.scene.flakes.filter { $0.source == id && $0.grainArea > 0 }
        return !grains.isEmpty
      }
      let arrival = (ProcessInfo.processInfo.systemUptime - started) * 1000
      let newRoof = bank(in: overlay)!.edge.minY + overlay.scene.origin.y
      let firstY = grains.map { $0.position.y + overlay.scene.origin.y }
      require(abs(roof - newRoof - 60) < 1 && firstY.allSatisfy { $0 > newRoof + 20 },
              "Grains started on the moved roof instead of the previous location")
      require(grains.count <= 14, "The economy grain cap was exceeded")
      require(figure?.parent == nil, "The window impulse did not break the snowman")
      titleEvent(.leftMouseDragged, dy: 0, anchor: anchor)
      titleEvent(.leftMouseUp, anchor: anchor)
      await waitFor("The first released grains did not keep falling") {
        zip(grains, firstY).contains { $0.position.y + overlay.scene.origin.y < $1 - 2 }
      }
      print(String(format: "PASS: display %u title-bar flick: %d grains in %.1f ms; first world Y %.1f…%.1f, old roof %.1f, new roof %.1f",
                   display, grains.count, arrival, firstY.min()!, firstY.max()!, roof, newRoof))
    }

    await verifyRelease(in: original, display: initialDisplay)
    var dismissalOverlay = original
    if let target = displays.first(where: { $0.key != initialDisplay })?.value.overlay {
      let a = original.window.frame
      let b = target.window.frame
      let left = a.minX < b.minX ? original : target
      let right = a.minX < b.minX ? target : original
      let seam = right.window.frame.minX
      let bottom = max(a.minY, b.minY)
      let top = min(a.maxY, b.maxY)
      let neighboringSpaces = fixture.collectionBehavior
      defer { fixture.collectionBehavior = neighboringSpaces }
      if abs(left.window.frame.maxX - seam) < 1 && top - bottom > 200 {
        // Keep the fixture visible on both physical displays even when
        // another app is maximized in the neighboring display's Space.
        fixture.collectionBehavior.insert(.canJoinAllSpaces)
        let y = top - fixture.frame.height - 155
        let width = fixture.frame.width
        fixture.setFrameOrigin(CGPoint(x: seam - width - 18, y: y))
        await waitFor("Starting window did not settle on the left of the seam") {
          bank(in: left) != nil && bank(in: right) == nil
        }
        let start = CGPoint(x: fixture.frame.midX + 30, y: fixture.frame.maxY - 12)
        func checkVisibleRoof() -> Bool {
          [left, right].allSatisfy { overlay in
            let display = overlay.window.frame
            let local = fixture.frame.offsetBy(dx: -display.minX, dy: -display.minY)
            let minX = max(0, local.minX + 12)
            let maxX = min(display.width, local.maxX - 12)
            let scene = overlay.scene
            let current = scene.banks.filter { $0.id == id }
            if fixture.frame.intersects(display), scene.frames[id] != local { return false }
            if maxX <= minX {
              return current.isEmpty
            }
            guard current.allSatisfy({ piece in
              piece.edge.minX >= minX && piece.edge.maxX <= maxX
                && piece.edge.minY == local.maxY && piece.node.position == piece.edge.origin
            }) else { return false }

            // A foreign window may cover the sliver on its own Space. Use
            // WindowServer hit testing as the visibility oracle for its center.
            let x = (minX + maxX) / 2
            let point = CGPoint(x: x + display.minX, y: fixture.frame.maxY - 8.5)
            var below = 0
            for _ in 0..<8 {
              let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: below)
              if hit == Int(id) { return current.contains { $0.edge.minX <= x && $0.edge.maxX >= x } }
              if hit <= 0 || hit == below { return current.isEmpty }
              if let ordinary = CGWindowID(exactly: hit), scene.frames[ordinary] != nil {
                return !current.contains { $0.edge.minX < x && $0.edge.maxX > x }
              }
              below = hit
            }
            return false
          }
        }
        func seamState() -> String {
          [left, right].map {
            let roof = fixture.frame.maxY - $0.scene.origin.y
            let blockers = $0.scene.frames.filter { other, rect in
              other != id && rect.minY <= roof + 10 && rect.maxY >= roof - 9
            }
            let order = WindowSnapshot.shared.rows.map(\.id).filter { $0 == id || blockers[$0] != nil }
            return "screen \($0.window.frame), ceiling \(String(describing: $0.scene.screenGeometry?.ceiling)), "
              + "sample \(String(describing: $0.scene.frames[id])), banks \($0.scene.banks.filter { $0.id == id }.map(\.edge)), "
              + "order \(order), fixture \(id), blockers \(blockers)"
          }.joined(separator: "; ")
        }
        titleEvent(.leftMouseDown, anchor: start)
        for (x, y) in [(35.0, -2.0), (width * 0.35, -7), (width * 0.72, -24),
                       (width + 1, -29), (width * 0.48, -32), (width + 25, -36)] {
          let previousNodes = [left, right].compactMap { bank(in: $0)?.node }
          titleEvent(.leftMouseDragged, dx: x, dy: y, anchor: start)
          await waitFor("A roof slice lagged at \(x), \(y), window \(fixture.frame). \(seamState())") {
            checkVisibleRoof()
          }
          let liveNodes = [left, right].compactMap { bank(in: $0)?.node }
          require(previousNodes.allSatisfy { old in liveNodes.contains { $0 === old } || old.parent == nil },
                  "A superseded roof node remained in the compositor")
        }
        titleEvent(.leftMouseUp, dx: width + 25, dy: -36, anchor: start)
        try? await Task.sleep(nanoseconds: 240_000_000)
        require(checkVisibleRoof(), "The roof changed position when the drag stopped")
        print("PASS: physical display seam, 5 pt slice, diagonal descent, reversal and stop; no lingering bank nodes")

        let providers = displays.mapValues { $0.overlay.scene.windowFrameOverrides }
        for display in displays.values { display.overlay.scene.windowFrameOverrides = nil }
        let returnGrab = CGPoint(x: fixture.frame.midX + 30, y: fixture.frame.maxY - 12)
        titleEvent(.leftMouseDown, anchor: returnGrab)
        let restingAcrossSeam = -width * 0.42
        for dx in [-75.0, -width * 0.6, -width - 30, restingAcrossSeam] {
          titleEvent(.leftMouseDragged, dx: dx, dy: -9, anchor: returnGrab)
          await waitFor("Quartz-only seam lag at \(dx). \(seamState())") { checkVisibleRoof() }
        }
        titleEvent(.leftMouseUp, dx: restingAcrossSeam, dy: -9, anchor: returnGrab)
        let releasedAtVersion = WindowSnapshot.shared.version
        try? await Task.sleep(nanoseconds: 420_000_000)
        require(WindowSnapshot.shared.version > releasedAtVersion && checkVisibleRoof(),
                "A roof appeared without support during the stationary Quartz refresh")
        for (id, display) in displays { display.overlay.scene.windowFrameOverrides = providers[id] ?? nil }
        print("PASS: Quartz-only crossing and stationary refresh with the window parked across both displays")

        fixture.setFrameOrigin(CGPoint(x: a.minX + 80, y: a.midY - 100))
        await waitFor("Could not return the test window to its original display") {
          guard let attached = bank(in: original) else { return false }
          return attached.edge.minY + a.minY == fixture.frame.maxY && bank(in: target) == nil
        }
      }
      let carried = bank(in: original)!
      carried.heights = carried.heights.map { _ in 11 }
      carried.dirty = true
      let frame = target.window.frame
      fixture.setFrameOrigin(CGPoint(x: frame.maxX - fixture.frame.width - 80, y: frame.midY - 100))
      fixture.makeKeyAndOrderFront(nil)
      await waitFor("Bank did not carry its profile across physical displays; fixture \(fixture.frame), target "
                    + "\(String(describing: target.scene.frames[id])), heights \(bank(in: target)?.heights.prefix(8) ?? [])") {
        guard let b = bank(in: target), bank(in: original) == nil else { return false }
        return b.edge.width >= 115 && b.heights.contains { abs($0 - 11) < 0.1 }
          && b.node.position == b.edge.origin
      }
      print("PASS: live WindowServer crossing carries the prior snow profile to the second screen")
      await waitFor("Economy did not settle on the destination display") {
        target.view.preferredFramesPerSecond <= 15
      }
      let secondDisplay = displays.first { $0.value.overlay.scene === target.scene }!.key
      await verifyRelease(in: target, display: secondDisplay)
      dismissalOverlay = target
    }

    func verifyDismissal(_ name: String, action: () -> Void) async {
      let frame = dismissalOverlay.window.frame
      fixture.setFrameOrigin(CGPoint(x: frame.maxX - fixture.frame.width - 100, y: frame.midY - 96))
      fixture.makeKeyAndOrderFront(nil)
      try? await Task.sleep(nanoseconds: 360_000_000)
      let scene = dismissalOverlay.scene
      await waitFor("Missing drift before \(name)") { bank(in: dismissalOverlay) != nil }
      let attached = bank(in: dismissalOverlay)!
      scene.clearSnow()
      attached.heights = attached.peaks.map { $0 * 0.9 }
      attached.dirty = true
      let actionAt = ProcessInfo.processInfo.systemUptime
      action()
      require(bank(in: dismissalOverlay) == nil, "The roof remained attached after \(name)")
      require(dismissalOverlay.view.preferredFramesPerSecond == 60,
              "The first falling frame still uses the economy presentation rate")
      let falling = scene.flakes.filter { $0.source == id && $0.grainArea > 0 }
      require(!falling.isEmpty && falling.count <= 14, "No bounded release on \(name)")
      let firstY = falling.map(\.position.y)
      await waitFor("Detached snow did not fall after \(name)") {
        zip(falling, firstY).contains { $0.position.y < $1 - 2 }
      }
      require(bank(in: dismissalOverlay) == nil, "A stale snapshot restored the roof after \(name)")
      let elapsed = (ProcessInfo.processInfo.systemUptime - actionAt) * 1000
      print(String(format: "PASS: native %@ detached %d grains; fall observed in %.1f ms",
                   name, falling.count, elapsed))
    }

    // AppKit uses the Dock for a regular app's minimize and restore lifecycle.
    NSApp.setActivationPolicy(.regular)
    guard let yellowButton = fixture.standardWindowButton(.miniaturizeButton),
      let yellowAction = yellowButton.action else { fail("Missing minimize button action") }
    await verifyDismissal("minimize button") {
      NSApp.sendAction(yellowAction, to: yellowButton.target, from: yellowButton)
    }
    await waitFor("AppKit did not miniaturize the fixture") { fixture.isMiniaturized }
    // AppKit sets the flag at the start of the Dock animation. Wait for the
    // transition before asking it to restore the same window.
    try? await Task.sleep(nanoseconds: 420_000_000)
    fixture.deminiaturize(nil)
    await waitFor("AppKit did not restore the fixture") { !fixture.isMiniaturized && fixture.isVisible }
    fixture.orderFrontRegardless()
    if let restoredDisplay = fixture.screen?.snowDisplayID, let display = displays[restoredDisplay] {
      dismissalOverlay = display.overlay
    }
    await waitFor("Restored window did not receive a new roof") { bank(in: dismissalOverlay) != nil }
    await verifyDismissal("close") { fixture.close() }
    NSApp.terminate(nil)
  }
}
