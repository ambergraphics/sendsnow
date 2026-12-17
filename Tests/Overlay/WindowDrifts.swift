import Cocoa
import SpriteKit

func checkWindowDrifts() {
  let scene = Snow(size: CGSize(width: 1200, height: 900))
  scene.intensityPercent = 0
  scene.nextPowerCheck = .infinity
  let id: CGWindowID = 21
  func place(x: CGFloat, y: CGFloat, at time: Double) {
    scene.update(time)
    scene.reconcile([Surface(id: id, frame: CGRect(x: x, y: y, width: 720, height: 180))], at: time)
  }

  place(x: 200, y: 440, at: 1)
  let bank = scene.banks.first { $0.id == id }!
  let original = bank.heights
  let drag: [(CGFloat, CGFloat)] = [(200, 436), (200, 432), (204, 430), (207, 428),
    (204, 433), (200, 440), (200, 440)]
  for (i, point) in drag.enumerated() {
    place(x: point.0, y: point.1, at: 1.04 + Double(i) * 0.04)
    precondition(scene.banks.contains { $0 === bank })
    precondition(bank.edge.origin == CGPoint(x: point.0 + 12, y: point.1 + 180))
    precondition(bank.node.position == bank.edge.origin)
    precondition(bank.heights == original && scene.flakes.isEmpty)
  }
  print("PASS: downward, diagonal, reversed and cancelled moves attach collision and render geometry")

  place(x: 260, y: 440, at: 1.32)
  let initialGrains = scene.flakes.filter { $0.grainArea > 0 }
  precondition(initialGrains.count > 0 && initialGrains.count <= 28)
  let removed = zip(original, bank.heights).reduce(CGFloat.zero) { $0 + ($1.0 - $1.1) } * bank.step
  precondition(abs(initialGrains.reduce(0) { $0 + $1.grainArea } - removed) < 0.0001)
  precondition(bank.heights.contains { $0 > 4 })
  for n in 1...96 {
    place(x: n.isMultiple(of: 2) ? 70 : 260, y: 440, at: 1.32 + Double(n) / 30)
    precondition(scene.flakes.filter { $0.grainArea > 0 }.count <= 96)
    precondition(zip(bank.heights, bank.peaks).allSatisfy { $0 >= 0.60 + 0.22 * $1 - 0.0001 })
  }
  let quiet = Snow(size: scene.size)
  quiet.lightOverlay = true
  let roof = Bank(CGRect(x: 60, y: 400, width: 900, height: 1), id: 33)
  for _ in 1...5 { quiet.shed(roof, fraction: 1, velocity: .zero, offset: .zero) }
  precondition(quiet.flakes.count == 14 && quiet.remainingGrainBudget == 0)
  print("PASS: impulse preserves grain mass and static cores with bounded live and quiet-frame budgets")

  let carrying = Snow(size: scene.size)
  carrying.lightOverlay = true
  for index in 0...32 {
    let frame = CGRect(x: 200 + Double(index) * 2.5, y: 440, width: 720, height: 180)
    carrying.reconcile([Surface(id: id, frame: frame)], at: 1 + Double(index) / 60)
    if index == 0 { continue }
    precondition(carrying.flakes.count == index / 16 * 2)
  }
  precondition(carrying.flakes.allSatisfy { $0.vy < 0 && $0.grainArea <= 4 })
  print("PASS: steady carry dusts two small grains per 40 pt and retains the bank")

  for rate in [60.0, 75.0] {
    let rapid = Snow(size: scene.size)
    rapid.lightOverlay = true
    let dt = 1 / rate
    func moveRoof(_ y: CGFloat, _ index: Int) {
      rapid.reconcile(
        [Surface(id: id, frame: CGRect(x: 200, y: y, width: 720, height: 180))],
        at: 1 + Double(index) * dt)
    }
    moveRoof(440, 0)
    let fixed = rapid.banks.first { $0.id == id }!
    moveRoof(446, 1)
    let first = rapid.flakes.filter { $0.source == id }
    precondition(!first.isEmpty && first.count <= 14)
    precondition(first.allSatisfy { $0.position.y >= 620 && $0.position.y < 635 && $0.vy < 0 })
    let releaseY = first.map { $0.position.y }
    moveRoof(435, 2)
    precondition(fixed.edge.minY == 615 && fixed.node.position.y == 615)
    precondition(first.map { $0.position.y } == releaseY)
    rapid.advanceFlakes(dt: 0.05, time: 1.1)
    precondition(zip(first, releaseY).allSatisfy { $0.position.y < $1 })
    print("PASS: \(Int(rate)) Hz impulse releases \(first.count) grains at the previous roof; grains fall independently")
  }

  for reversal in [false, true] {
    let rapid = Snow(size: scene.size)
    rapid.lightOverlay = true
    func moveRoof(_ y: CGFloat, _ index: Int) {
      rapid.reconcile(
        [Surface(id: id, frame: CGRect(x: 200, y: y, width: 720, height: 180))],
        at: 1 + Double(index) / 60)
    }
    // Accelerate in increments below the impulse threshold, then reverse
    // or hold the position long enough to establish a genuine stop.
    for (i, y) in [440.0, 442, 446, 452, 460].enumerated() { moveRoof(y, i) }
    precondition(rapid.flakes.isEmpty)
    moveRoof(reversal ? 452 : 460, 5)
    if !reversal {
      precondition(rapid.flakes.isEmpty)
      moveRoof(460, 6)
    }
    precondition(rapid.flakes.contains { $0.source == id && $0.position.y >= 640 && $0.vy < 0 })
  }
  print("PASS: steady acceleration holds the crust, sharp braking and reversal release from the prior roof")

  let first = Snow(size: CGSize(width: 1000, height: 900))
  let second = Snow(size: first.size)
  second.neighboringBankSample = { [weak first] id, x, time in
    first?.localBankSample(for: id, windowX: x, at: time)
  }
  func window(x: CGFloat) -> Surface {
    Surface(id: id, frame: CGRect(x: x, y: 300, width: 500, height: 180))
  }
  first.reconcile([window(x: 400)], at: 1)
  let originalBank = first.banks.first { $0.id == id }!
  originalBank.heights = originalBank.heights.map { _ in 3 }
  first.extras.buildSnowman(on: originalBank, in: first)
  let figure = first.children.first { $0.name == "snowman" }!
  first.reconcile([window(x: 650)], at: 1.5, presentWindowIDs: [id])
  second.reconcile([window(x: -350)], at: 1.5, presentWindowIDs: [id])
  precondition(second.banks.first { $0.id == id }!.heights.allSatisfy { abs($0 - 3) < 0.001 })
  first.reconcile([], at: 2, presentWindowIDs: [id])
  second.reconcile([window(x: 40)], at: 2, presentWindowIDs: [id])
  first.extras.transferAnchoredFigures(from: first, among: [first, second])
  precondition(figure.parent === second && !figure.isHidden && abs(figure.position.x - 290) < 0.001)
  precondition(second.banks.first { $0.id == id }!.heights.allSatisfy { abs($0 - 3) < 0.001 })
  precondition(first.flakes.isEmpty && second.flakes.isEmpty)
  second.reconcile([], at: 2.08, presentWindowIDs: [])
  precondition(second.flakes.contains { $0.source == id && $0.grainArea > 0 })
  precondition(second.localBankHeight(for: id, windowX: 45, at: 2.08) == nil)
  print("PASS: clipped ledges transfer between displays and genuine close sheds once")

  second.reconcile([window(x: 40)], at: 2.4, presentWindowIDs: [id])
  let stale = second.banks.first { $0.id == id }!
  stale.heights = stale.heights.map { _ in 9 }
  second.reconcile([], at: 2.5, presentWindowIDs: [id])
  first.reconcile([window(x: 400)], at: 2.55, presentWindowIDs: [id])
  let carriedAgain = first.banks.first { $0.id == id }!
  carriedAgain.heights = carriedAgain.heights.map { _ in 3 }
  first.reconcile([], at: 2.9, presentWindowIDs: [id])
  second.reconcile([window(x: 40)], at: 2.9, presentWindowIDs: [id])
  precondition(second.banks.first { $0.id == id }!.heights.allSatisfy { abs($0 - 3) < 0.001 })
  print("PASS: returning to a display restores the newest roof profile over its stale archive")

  let seamLeft = Snow(size: first.size)
  let seamRight = Snow(size: first.size)
  for (index, x) in [517.0, 765, 983, 700, 1000].enumerated() {
    let updated = CGRect(x: x, y: 460 - CGFloat(index * 3), width: 500, height: 180)
    for (scene, offset) in [(seamLeft, 0.0), (seamRight, 1000.0)] {
      let oldNodes = scene.banks.filter { $0.id == id }.map(\.node)
      let frame = updated.offsetBy(dx: -offset, dy: 0)
      scene.reconcile([Surface(id: id, frame: frame)], at: 4 + Double(index) * 0.5,
                      presentWindowIDs: [id])
      let left = max(0, frame.minX + 12)
      let right = min(1000, frame.maxX - 12)
      let slices = scene.banks.filter { $0.id == id }
      if right > left {
        precondition(slices.count == 1 && slices[0].edge == CGRect(x: left, y: frame.maxY,
                                                                   width: right - left, height: 1))
        precondition(slices[0].node.position == slices[0].edge.origin)
      } else {
        precondition(slices.isEmpty)
      }
      precondition(oldNodes.allSatisfy { old in slices.contains { $0.node === old } || old.parent == nil })
    }
  }
  print("PASS: both five-point seam slices, diagonal descent and reversal stay inside the current roof")
  do {
    let other: CGWindowID = 22
    let auxiliary = 80
    let point = CGPoint(x: 12, y: 430)
    var budget = 8
    func check(_ hits: [Int], expected: Bool) {
      var queried = [0]
      var index = 0
      let actual = seamRoofIsSupported(by: id, at: point, ordinary: [id, other],
                                       remaining: &budget) { p, below in
        precondition(p == point && below == queried.last)
        let hit = hits[index]
        index += 1
        queried.append(hit)
        return hit
      }
      precondition(actual == expected && index == hits.count)
    }
    check([0], expected: false)
    check([auxiliary, 0], expected: false)
    check([auxiliary, Int(id)], expected: true)
    check([Int(other)], expected: false)
    check([Int(id)], expected: true)
    precondition(budget == 1)
  }
  print("PASS: WindowServer seam check removes ghost roofs over desktop and skips auxiliary hit targets")

  let spaces = Snow(size: first.size)
  let visible = window(x: 60)
  spaces.reconcile([visible], at: 1)
  let beforeSpaceChange = spaces.banks.first { $0.id == id }!
  for i in beforeSpaceChange.heights.indices { beforeSpaceChange.heights[i] = 2.5 }
  spaces.reconcile([], at: 1.1, presentWindowIDs: [id], onScreenWindowIDs: [])
  spaces.reconcile([], at: 10, presentWindowIDs: [id], onScreenWindowIDs: [])
  precondition(spaces.localBankHeight(for: id, windowX: 30, at: 10) == nil)
  spaces.reconcile([visible], at: 10.1, presentWindowIDs: [id], onScreenWindowIDs: [id])
  precondition(spaces.banks.first { $0.id == id }!.heights.allSatisfy { abs($0 - 2.5) < 0.001 })
  spaces.reconcile([], at: 10.2, presentWindowIDs: [id], onScreenWindowIDs: [])
  spaces.clearSnow()
  precondition(spaces.recentBankSlices.isEmpty && spaces.flakes.isEmpty)
  print("PASS: a prolonged Space change restores the prior bank and Clear Snow clears archived profiles")

  let delayedClose = Snow(size: first.size)
  delayedClose.reconcile([visible], at: 1)
  let delayedRoof = delayedClose.banks.first { $0.id == id }!
  let initialMass = delayedRoof.heights.reduce(0, +) * delayedRoof.step
  delayedClose.reconcile([], at: 1.1, presentWindowIDs: [id], onScreenWindowIDs: [])
  precondition(delayedClose.flakes.isEmpty)
  delayedClose.reconcile([], at: 1.25, presentWindowIDs: [], onScreenWindowIDs: [])
  precondition(delayedClose.recentBankSlices.isEmpty && !delayedClose.flakes.isEmpty)
  for time in [1.25, 1.3, 1.35] {
    delayedClose.reconcile([], at: time, presentWindowIDs: [], onScreenWindowIDs: [])
    let emitted = delayedClose.flakes.reduce(CGFloat.zero) { $0 + $1.grainArea }
    let queued = delayedClose.pendingWindowFalls.flatMap(\.remaining).reduce(CGFloat.zero) { $0 + $1.area }
    precondition(abs(emitted + queued - initialMass) < 0.001)
  }

  let archive = Snow(size: first.size)
  var alive = Set<CGWindowID>()
  for i in 1...100 {
    let distinctID = CGWindowID(i)
    let distinctWindow = Surface(id: distinctID, frame: visible.frame)
    alive.insert(distinctID)
    let time = 1 + Double(i) / 5
    archive.reconcile([distinctWindow], at: time, presentWindowIDs: alive, onScreenWindowIDs: [distinctID])
    archive.reconcile([], at: time + 0.1, presentWindowIDs: alive, onScreenWindowIDs: [])
  }
  precondition(archive.recentBankSlices.count == 96 && archive.recentBankSlices[1] == nil)
  print("PASS: delayed close sheds once and the archive evicts its oldest profile at 96 IDs")
}
