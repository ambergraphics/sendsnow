import AppKit
import SpriteKit

func checkBallGestures() {
  guard let screen = NSScreen.screens.first else { return }
  let scene = Snow(size: screen.frame.size)
  scene.origin = screen.frame.origin
  let bank = Bank(CGRect(x: 80, y: 180, width: 580, height: 1), id: 82)
  bank.heights = bank.heights.map { _ in 5 }
  scene.banks = [bank]
  let panel = BallGrip.panel(for: screen, scene: scene, drift: true)
  let grip = panel.contentView as! BallGrip
  defer { panel.orderOut(nil) }

  func event(_ type: NSEvent.EventType, _ p: CGPoint, at time: Double) -> NSEvent {
    let location = panel.convertPoint(
      fromScreen: CGPoint(x: p.x + scene.origin.x, y: p.y + scene.origin.y))
    return NSEvent.mouseEvent(
      with: type, location: location, modifierFlags: [], timestamp: time,
      windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
      pressure: 1)!
  }

  let buildPoint = CGPoint(x: 220, y: 183)
  let beforeBuild = bank.heights
  for tier in 1...3 {
    precondition(scene.updateScoop(at: buildPoint, dragging: false))
    grip.mouseDown(with: event(.leftMouseDown, buildPoint, at: Double(tier)))
    precondition(scene.ball.phase == .ready && scene.ball.body.isHidden)
    grip.mouseUp(with: event(.leftMouseUp, buildPoint, at: Double(tier) + 0.05))
    precondition(scene.extras.stackHeight(near: buildPoint.x, on: bank) == tier)
  }
  precondition(bank.heights == beforeBuild)

  var targets = 0
  var ends = 0
  scene.onDesktopSnow = { _, phase in
    if case .drag = phase { targets += 1 }
    if case .end = phase { ends += 1 }
    return false
  }

  let press = CGPoint(x: 360, y: 183)
  let smallMotion = CGPoint(x: 363, y: 183)
  let roll = CGPoint(x: 490, y: 183)
  precondition(scene.updateScoop(at: press, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, press, at: 4))
  grip.mouseDragged(with: event(.leftMouseDragged, smallMotion, at: 4.1))
  precondition(scene.ball.phase == .ready)
  grip.mouseDragged(with: event(.leftMouseDragged, roll, at: 4.4))
  precondition(scene.ball.phase == .held && scene.ball.radius > 15 && targets == 0)
  grip.mouseUp(with: event(.leftMouseUp, roll, at: 4.6))
  precondition(scene.ball.phase == .parked && targets == 0)

  let packed = scene.ball.body.position
  let secondBuildPoint = CGPoint(x: 125, y: 183)
  precondition(scene.updateScoop(at: secondBuildPoint, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, secondBuildPoint, at: 4.7))
  grip.mouseUp(with: event(.leftMouseUp, secondBuildPoint, at: 4.75))
  precondition(scene.extras.stackHeight(near: secondBuildPoint.x, on: bank) == 1)
  precondition(scene.ball.phase == .parked && scene.ball.body.position == packed)
  precondition(scene.updateScoop(at: packed, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, packed, at: 5))
  scene.ball.step(0.25, in: scene)
  precondition(targets == 0)
  scene.ball.step(0.12, in: scene)
  precondition(targets == 1)
  grip.mouseUp(with: event(.leftMouseUp, packed, at: 5.4))
  precondition(scene.ball.phase == .parked && ends == 1)
  print("PASS: AppKit roof click stacks three tiers, drag sculpts, holding a packed ball opens Send")

  let sendEventsBeforeCarry = targets
  scene.ball.reset()
  scene.ball.stacksPackedBalls = true
  scene.extras.clear()
  bank.heights = bank.heights.map { _ in 5 }
  let baseX: CGFloat = 340
  func rollBall(from startX: CGFloat, to endX: CGFloat, at time: Double,
                travelTime: Double = 0.35, pause: Double = 0.15) {
    let start = CGPoint(x: startX, y: 183)
    let end = CGPoint(x: endX, y: 183)
    precondition(scene.updateScoop(at: start, dragging: false))
    grip.mouseDown(with: event(.leftMouseDown, start, at: time))
    grip.mouseDragged(with: event(.leftMouseDragged, end, at: time + travelTime))
    grip.mouseUp(with: event(.leftMouseUp, end, at: time + travelTime + pause))
  }
  rollBall(from: 210, to: baseX, at: 6)
  precondition(scene.ball.phase == .parked && scene.extras.stackHeight(near: baseX, on: bank) == 0)
  let first = scene.ball.body.position
  precondition(scene.updateScoop(at: first, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, first, at: 7))
  grip.mouseUp(with: event(.leftMouseUp, first, at: 7.08))
  precondition(scene.ball.phase == .ready && scene.extras.stackHeight(near: baseX, on: bank) == 1)

  rollBall(from: 470, to: baseX + 9, at: 8)
  precondition(scene.ball.phase == .ready && scene.extras.stackHeight(near: baseX, on: bank) == 2)

  rollBall(from: 110, to: 169, at: 9)
  precondition(scene.ball.phase == .parked)
  let third = scene.ball.body.position
  let stack = CGPoint(x: baseX, y: 222)
  precondition(scene.updateScoop(at: third, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, third, at: 10))
  precondition(scene.ball.phase == .held, "A parked ball could not be picked up")
  grip.mouseDragged(with: event(.leftMouseDragged, stack, at: 10.3))
  precondition(hypot(scene.ball.body.position.x - stack.x, scene.ball.body.position.y - stack.y) < 2,
               "The carried ball stopped at \(scene.ball.body.position) before \(stack)")
  scene.ball.step(0.42, in: scene)
  grip.mouseUp(with: event(.leftMouseUp, stack, at: 10.45))
  let tiers = scene.extras.stackHeight(near: baseX, on: bank)
  precondition(targets == sendEventsBeforeCarry && scene.ball.phase == .ready
    && tiers == 3, "Carried ball release left \(tiers) tiers, \(targets) Send events, phase \(scene.ball.phase)")
  print("PASS: three separately rolled balls build one snowman by tapping, rolling and carrying; Send stays closed while carrying")

  let figure = scene.children.first { $0.name == "snowman" }!
  func topTierCenter() -> CGPoint {
    let head = figure.childNode(withName: "head")!
    return CGPoint(x: figure.position.x + head.position.x, y: figure.position.y + head.position.y)
  }
  let farSnow = CGPoint(x: baseX + 115, y: bank.edge.minY + 3)
  let headCenter = topTierCenter()
  precondition(scene.updateScoop(at: headCenter, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, headCenter, at: 11))
  precondition(scene.ball.phase == .held && scene.extras.stackHeight(near: baseX, on: bank) == 2)
  grip.mouseDragged(with: event(.leftMouseDragged, farSnow, at: 11.35))
  scene.ball.cancel(in: scene)
  precondition(scene.ball.phase == .ready && topTierCenter() == headCenter)

  precondition(scene.updateScoop(at: headCenter, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, headCenter, at: 12))
  grip.mouseDragged(with: event(.leftMouseDragged, farSnow, at: 12.35))
  grip.mouseUp(with: event(.leftMouseUp, farSnow, at: 12.5))
  precondition(scene.ball.phase == .parked && scene.extras.stackHeight(near: baseX, on: bank) == 2)
  let detached = scene.ball.body.position
  precondition(scene.updateScoop(at: detached, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, detached, at: 13))
  grip.mouseDragged(with: event(.leftMouseDragged, headCenter, at: 13.35))
  grip.mouseUp(with: event(.leftMouseUp, headCenter, at: 13.5))
  precondition(scene.ball.phase == .ready && scene.extras.stackHeight(near: baseX, on: bank) == 3)
  print("PASS: top-tier drag makes a separate snowball, cancellation returns it, and gentle placement rebuilds the figure")

  let looseTiers = figure.children.compactMap { $0 as? SKSpriteNode }
  precondition(looseTiers.count == 3)
  let lower = Bank(CGRect(x: 0, y: 80, width: scene.size.width, height: 1), id: 83)
  lower.heights = lower.heights.map { _ in 2 }
  scene.banks.append(lower)
  bank.heights = bank.heights.map { _ in 5 }
  rollBall(from: 105, to: 169, at: 14)
  precondition(scene.ball.phase == .parked)
  let snowball = scene.ball.body.position
  precondition(scene.updateScoop(at: snowball, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, snowball, at: 15))
  let windup = CGPoint(x: 220, y: 240)
  grip.mouseDragged(with: event(.leftMouseDragged, windup, at: 15.1))
  grip.mouseUp(with: event(.leftMouseUp, CGPoint(x: 243, y: 240), at: 15.185))
  let throwSpeed = hypot(scene.ball.velocity.dx, scene.ball.velocity.dy)
  precondition(scene.ball.phase == .flying && throwSpeed > 235 && throwSpeed < 400,
               "The fixture did not produce a moderate throw: \(throwSpeed)")
  for _ in 0..<90 where figure.parent != nil && scene.ball.phase == .flying {
    scene.ball.step(1 / 120, in: scene)
  }
  precondition(figure.parent == nil && looseTiers.allSatisfy { $0.parent === scene },
               "A rolled snowball passed through the snowman instead of dislodging all three tiers")
  func settledSnowArea() -> CGFloat {
    bank.heights.reduce(0, +) * bank.step + lower.heights.reduce(0, +) * lower.step
  }
  let beforeLanding = settledSnowArea()
  let starts = looseTiers.map(\.position)
  scene.extras.step(1 / 120, in: scene)
  precondition(zip(looseTiers, starts).allSatisfy { $0.position != $1 })
  var crumbled = 0
  for _ in 0..<200 where crumbled < looseTiers.count {
    let before = scene.flakes.count
    scene.extras.step(1 / 120, in: scene)
    let landed = looseTiers.filter { $0.parent == nil }.count
    if landed > crumbled {
      precondition(scene.flakes.dropFirst(before).contains { $0.grainArea > 0 },
                   "A detached tier disappeared on landing without scattering snow")
      crumbled = landed
    }
  }
  precondition(crumbled == 3 && settledSnowArea() > beforeLanding,
               "The three tiers did not settle into loose snow on their supports")
  print("PASS: AppKit roll and moderate throw dislodge all three snowman tiers; each crumbles on landing")

  scene.ball.reset()
  bank.heights = bank.heights.map { _ in 5 }
  rollBall(from: 105, to: 169, at: 20, travelTime: 0.16, pause: 0.01)
  precondition(scene.ball.phase == .parked, "A quick roll released along the roof turned into a throw")
  let firstParked = scene.ball.body.position
  rollBall(from: 565, to: 500, at: 21, travelTime: 0.16, pause: 0.01)
  let secondParked = scene.ball.body.position
  precondition(scene.ball.packedBall(at: firstParked) !== scene.ball
    && scene.ball.packedBall(at: firstParked) != nil
    && scene.ball.packedBall(at: secondParked) === scene.ball,
    "Rolling a second ball replaced the first")

  func pickUpBall(at point: CGPoint, time: Double) {
    precondition(scene.updateScoop(at: point, dragging: false))
    grip.mouseDown(with: event(.leftMouseDown, point, at: time))
    precondition(scene.ball.phase == .held, "A waiting ball did not accept a new drag")
  }
  let movedPoint = CGPoint(x: 235, y: firstParked.y)
  pickUpBall(at: firstParked, time: 22)
  grip.mouseDragged(with: event(.leftMouseDragged, movedPoint, at: 22.35))
  grip.mouseUp(with: event(.leftMouseUp, movedPoint, at: 22.5))
  let movedParked = scene.ball.body.position
  precondition(movedParked.x == movedPoint.x && scene.ball.packedBall(at: secondParked) != nil)
  let baseRadius = scene.ball.radius
  pickUpBall(at: secondParked, time: 24)
  let torsoPlacement = CGPoint(x: movedParked.x + 5, y: movedParked.y + baseRadius + scene.ball.radius + 8)
  let torsoApproach = CGPoint(x: torsoPlacement.x, y: torsoPlacement.y + 28)
  grip.mouseDragged(with: event(.leftMouseDragged, torsoApproach, at: 24.35))
  grip.mouseUp(with: event(.leftMouseUp, torsoPlacement, at: 24.435))
  precondition(scene.extras.stackHeight(near: movedPoint.x, on: bank) == 2,
               "Lowering a carried ball onto an untouched parked ball did not make a two-tier snowman")
  rollBall(from: 385, to: 320, at: 25)
  let thirdParked = scene.ball.body.position
  precondition(scene.ball.packedBall(at: thirdParked) != nil)
  pickUpBall(at: thirdParked, time: 26)
  let twoTiers = scene.children.first { $0.name == "snowman" }!
  let top = twoTiers.childNode(withName: "head") as! SKSpriteNode
  let topPlacement = CGPoint(x: movedPoint.x - 6,
                             y: twoTiers.position.y + top.position.y + top.size.height / 3.6
                               + scene.ball.radius + 8)
  let topApproach = CGPoint(x: topPlacement.x, y: topPlacement.y + 25)
  grip.mouseDragged(with: event(.leftMouseDragged, topApproach, at: 26.35))
  grip.mouseUp(with: event(.leftMouseUp, topPlacement, at: 26.435))
  precondition(scene.extras.stackHeight(near: movedPoint.x, on: bank) == 3)
  let rebuilt = scene.children.first { $0.name == "snowman" }!
  let rebuiltHead = rebuilt.childNode(withName: "head")!
  let rebuiltHeadPosition = CGPoint(x: rebuilt.position.x + rebuiltHead.position.x,
                                    y: rebuilt.position.y + rebuiltHead.position.y)
  precondition(scene.updateScoop(at: rebuiltHeadPosition, dragging: false))
  grip.mouseDown(with: event(.leftMouseDown, rebuiltHeadPosition, at: 27))
  let removedTier = CGPoint(x: 345, y: movedPoint.y)
  grip.mouseDragged(with: event(.leftMouseDragged, removedTier, at: 27.35))
  grip.mouseUp(with: event(.leftMouseUp, removedTier, at: 27.5))
  precondition(scene.extras.stackHeight(near: movedPoint.x, on: bank) == 2
    && scene.ball.packedBall(at: scene.ball.body.position) != nil)
  print("PASS: parked balls remain independent through rolling, pickup, relocation, stacking and disassembly")

  func checkDrop(dx: CGFloat, dy: CGFloat, closes: Bool = false, budgetUsed: Bool = false) {
    let scene = Snow(size: CGSize(width: 720, height: 600))
    scene.lightOverlay = true
    let upper = Surface(id: 96, frame: CGRect(x: 100, y: 330, width: 520, height: 90))
    let lower = Surface(id: 97, frame: CGRect(x: 80, y: 130, width: 560, height: 90))
    scene.reconcile([upper, lower], at: 1)
    let roof = scene.banks.first { $0.id == upper.id }!
    let landing = scene.banks.first { $0.id == lower.id }!
    let beforeImpact = landing.heights
    let point = CGPoint(x: 350, y: roof.edge.minY + 4)
    scene.ball.scoop(point, at: 1, bank: roof)
    scene.ball.release(point, at: 1.1, in: scene)
    precondition(scene.ball.phase == .parked)
    let rested = scene.ball.body.position

    let other = Surface(id: lower.id, frame: lower.frame.offsetBy(dx: 2, dy: 0))
    scene.reconcile([upper, other], at: 1.12)
    precondition(scene.ball.phase == .parked && scene.ball.body.position == rested)
    if closes {
      // This fixture isolates the ball's breakup from the separate roof burst.
      roof.heights = roof.heights.map { _ in 0 }
      precondition(scene.dismissWindow(upper.id))
    } else {
      let moved = Surface(id: upper.id, frame: upper.frame.offsetBy(dx: dx, dy: dy))
      scene.reconcile([moved, other], at: 1.15)
    }
    precondition(scene.ball.phase == .flying && scene.ball.body.position == rested)
    scene.ball.step(1.0 / 60, in: scene)
    precondition(scene.ball.phase == .flying && scene.ball.body.position.x == rested.x
      && scene.ball.body.position.y < rested.y)

    if budgetUsed {
      while scene.remainingGrainBudget > 0 {
        _ = scene.spawnGrain(at: CGPoint(x: 0, y: 570), area: 1, source: upper.id)
      }
    }
    for _ in 0..<90 where scene.ball.phase == .flying {
      scene.ball.step(1.0 / 180, in: scene)
    }
    precondition(scene.ball.phase == .settling && !scene.ball.body.isHidden
      && scene.ball.body.yScale < 0.8)
    let contact = scene.ball.body.position.y - scene.ball.radius * scene.ball.body.yScale
    precondition(contact >= landing.edge.minY && contact <= landing.edge.minY + 15)
    let chips = scene.flakes.filter { $0.source == lower.id && $0.grainArea > 0 }
    if budgetUsed {
      precondition(chips.isEmpty)
    } else {
      precondition(!chips.isEmpty && chips.count <= 14)
      precondition(chips.allSatisfy {
        abs($0.position.x - rested.x) < scene.ball.radius * 0.32 && $0.vy < 110
      })
      precondition(chips.contains { $0.vx < 0 } && chips.contains { $0.vx > 0 })
      precondition(chips.map(\.grainArea).max()! > 3 * chips.map(\.grainArea).min()!)
    }
    let deposited = zip(landing.heights, beforeImpact).reduce(CGFloat.zero) { $0 + $1.0 - $1.1 }
      * landing.step
    precondition(deposited > 0)
    let mass = deposited + chips.reduce(CGFloat.zero) { $0 + $1.grainArea }
    precondition(abs(mass - 0.46 * scene.ball.radius * scene.ball.radius) < 0.001)
    scene.ball.step(0.075, in: scene)
    precondition(scene.ball.body.isHidden)
  }

  checkDrop(dx: 2, dy: 0)
  checkDrop(dx: 0, dy: -2)
  checkDrop(dx: 3, dy: 2)
  checkDrop(dx: 620, dy: 0)
  checkDrop(dx: 0, dy: 0, closes: true)
  checkDrop(dx: 2, dy: 0, budgetUsed: true)
  print("PASS: dropped balls squash on the contact, scatter locally and leave a mound even at the grain cap")
}
