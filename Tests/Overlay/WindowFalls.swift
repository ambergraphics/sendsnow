import Cocoa
import SpriteKit

func checkWindowFallLanding() {
  let scene = Snow(size: CGSize(width: 1100, height: 900))
  scene.intensityPercent = 0
  scene.nextPowerCheck = .infinity
  let upper = Surface(id: 30, frame: CGRect(x: 300, y: 540, width: 360, height: 180))
  let lower = Surface(id: 31, frame: CGRect(x: 80, y: 300, width: 920, height: 180))
  let below = Surface(id: 32, frame: CGRect(x: 80, y: 70, width: 920, height: 130))
  scene.reconcile([upper, lower, below], at: 1)

  func bank(_ id: CGWindowID) -> Bank {
    scene.banks.first { $0.id == id }!
  }
  func area(_ b: Bank) -> CGFloat { b.heights.reduce(0, +) * b.step }

  let source = bank(upper.id)
  let landing = bank(lower.id)
  let farBank = bank(below.id)
  let floor = bank(0)
  landing.heights = landing.heights.map { _ in 3 }
  let initialLanding = area(landing)
  let initialFar = area(farBank)
  let initialFloor = area(floor)
  let blockedSide = scene.roofHit(
    from: CGPoint(x: 40, y: landing.edge.minY + 1),
    to: CGPoint(x: 100, y: landing.edge.minY - 5), excluding: nil)
  precondition(blockedSide == nil)

  scene.extras.buildSnowman(on: source, in: scene)
  let figure = scene.children.first { $0.name == "snowman" }!
  let head = figure.childNode(withName: "head") as! SKSpriteNode
  let headSize = head.size
  var textures = Set<ObjectIdentifier>()
  for skin in SnowmanSkin.allCases {
    scene.extras.snowmanSkin = skin
    precondition(figure.childNode(withName: "head") === head && head.size == headSize)
    textures.insert(ObjectIdentifier(head.texture!))
  }
  precondition(textures.count == 3)
  print("PASS: three snowman skins change the texture and keep the original physical head")

  let skinsScene = Snow(size: CGSize(width: 940, height: 600))
  let skinsRoof = Bank(CGRect(x: 60, y: 210, width: 820, height: 1), id: 33)
  skinsScene.banks = [skinsRoof]
  skinsScene.extras.snowmanSkin = nil
  for x: CGFloat in [160, 340, 520, 700] {
    let position = CGPoint(x: x, y: skinsRoof.edge.minY)
    for radius: CGFloat in [24, 19, 15] {
      skinsScene.extras.place(at: position, radius: radius, on: skinsRoof, in: skinsScene)
    }
  }
  let randomHeads = skinsScene.children.filter { $0.name == "snowman" }.compactMap {
    $0.childNode(withName: "head") as? SKSpriteNode
  }
  precondition(randomHeads.count == 4)
  let randomTextures = randomHeads.map { ObjectIdentifier($0.texture!) }
  precondition(Set(randomTextures.prefix(3)) == textures && randomTextures[2] != randomTextures[3])
  skinsScene.extras.positionAnchoredFigures(in: skinsScene)
  precondition(randomHeads.map { ObjectIdentifier($0.texture!) } == randomTextures)
  skinsScene.extras.snowmanSkin = .alpine
  skinsScene.extras.snowmanSkin = nil
  precondition(Set(randomHeads.map { ObjectIdentifier($0.texture!) }).count == 1)
  print("PASS: random snowman outfits cycle through all three skins without recoloring existing figures")

  let startX = figure.position.x
  let moved = Surface(id: upper.id, frame: upper.frame.offsetBy(dx: 12, dy: -4))
  scene.reconcile([moved, lower, below], at: 1.08)
  precondition(figure.parent === scene && abs(figure.position.x - startX - 12) < 0.001)
  let parts = figure.children.compactMap { $0 as? SKSpriteNode }
  precondition(parts.count == 3)
  let worldPositions = parts.map { CGPoint(x: figure.position.x, y: figure.position.y + $0.position.y) }
  precondition(scene.dismissWindow(upper.id))
  precondition(figure.parent == nil)
  precondition(zip(parts, worldPositions).allSatisfy { part, position in
    part.parent === scene && hypot(part.position.x - position.x, part.position.y - position.y) < 0.001
  })
  let detached = scene.flakes.filter { $0.source == upper.id }
  precondition(!detached.isEmpty && detached.count <= 28)
  precondition(detached.allSatisfy {
    $0.grainArea > 0 && $0.vy < 0
      && $0.position.x >= source.edge.minX && $0.position.x <= source.edge.maxX
  })
  let roofGrains = detached.dropFirst(2 * parts.count)
  precondition(!roofGrains.isEmpty && roofGrains.allSatisfy {
    $0.position.y >= source.edge.minY - 3 && $0.position.y <= source.edge.minY + 15
  })
  let roofSnow = area(source)
  let airborne = roofGrains.reduce(CGFloat.zero) { $0 + $1.grainArea }
  let queued = scene.pendingWindowFalls.flatMap(\.remaining).reduce(CGFloat.zero) { $0 + $1.area }
  precondition(abs(airborne + queued - roofSnow) < 0.001)
  let figureSnow = parts.reduce(CGFloat.zero) { $0 + 2.7 * $1.size.width / 3.6 }
  precondition(abs(area(landing) - initialLanding) < 0.001)
  precondition(source.node.parent == nil && !scene.banks.contains { $0.id == upper.id })
  precondition(!scene.dismissWindow(upper.id) && scene.flakes.count == detached.count)

  func runFall(in scene: Snow, from start: Double) -> Bool {
    var scattered = false
    for i in 1...150 {
      scene.update(start + Double(i) / 60)
      precondition(scene.flakes.filter { $0.grainArea > 0 }.count <= 96)
      if scene.flakes.contains(where: { $0.grainArea > 0 && $0.vy > 0 }) {
        scattered = true
      }
    }
    return scattered
  }
  precondition(runFall(in: scene, from: 1.08))
  precondition(scene.flakes.isEmpty)
  precondition(abs(area(landing) - initialLanding - roofSnow - figureSnow) < 0.001,
               "released \(roofSnow + figureSnow), nearby \(area(landing) - initialLanding), "
                 + "far \(area(farBank) - initialFar), floor \(area(floor) - initialFloor)")
  precondition(abs(area(farBank) - initialFar) < 0.001 && abs(area(floor) - initialFloor) < 0.001)
  precondition(parts.allSatisfy { $0.parent == nil })
  precondition(scene.children.allSatisfy { $0.name != "snowman" })
  print("PASS: closing a roof drops one burst from its old coordinates; the lower roof retains its released grain mass")
  print("PASS: a carried snowman follows the roof; parts shed in flight and crumble into a lower roof")

  let occluded = Snow(size: scene.size)
  occluded.reconcile([upper], at: 1)
  let oldRoof = occluded.banks.first { $0.id == upper.id }!
  oldRoof.heights = oldRoof.heights.map { _ in 5 }
  occluded.reconcile([], at: 1.1, presentWindowIDs: [upper.id], onScreenWindowIDs: [upper.id])
  occluded.reconcile([], at: 1.26, presentWindowIDs: [upper.id], onScreenWindowIDs: [upper.id])
  precondition(oldRoof.node.parent == nil && occluded.flakes.isEmpty)
  precondition(occluded.recentBankSlices[upper.id]?.awaitingDisappearanceCheck == false)
  precondition(occluded.dismissWindow(upper.id, includeRecentRoof: true))
  precondition(occluded.flakes.allSatisfy {
    $0.isWindowFall && $0.source == upper.id && $0.vy < 0
      && $0.position.y >= oldRoof.edge.minY && $0.position.y <= oldRoof.edge.minY + 5
  })
  precondition(!occluded.dismissWindow(upper.id, includeRecentRoof: true))
  print("PASS: confirmed dismissal releases a just-occluded roof once, from its original height")

  let floorScene = Snow(size: scene.size)
  floorScene.intensityPercent = 0
  floorScene.nextPowerCheck = .infinity
  floorScene.reconcile([upper], at: 1)
  let base = floorScene.banks.first { $0.id == 0 }!
  let baseBefore = area(base)
  floorScene.extras.buildSnowman(on: floorScene.banks.first { $0.id == upper.id }!, in: floorScene)
  precondition(floorScene.dismissWindow(upper.id))
  precondition(runFall(in: floorScene, from: 1))
  precondition(floorScene.flakes.isEmpty && floorScene.children.allSatisfy { $0.name != "snowman" })
  precondition(area(base) > baseBefore + figureSnow)
  print("PASS: detached snowman parts crumble and settle into the floor without forming new snowballs")

  let packedScene = Snow(size: CGSize(width: 1050, height: 900))
  packedScene.intensityPercent = 0
  packedScene.lightOverlay = true
  packedScene.nextPowerCheck = .infinity
  let wide = Surface(id: 62, frame: CGRect(x: 125, y: 545, width: 800, height: 130))
  let packedLower = Surface(id: 63, frame: CGRect(x: 125, y: 240, width: 800, height: 130))
  packedScene.reconcile([wide, packedLower], at: 1)
  for bank in packedScene.banks { bank.heights = bank.heights.map { _ in 15 } }
  let packedFloor = packedScene.banks.first { $0.id == 0 }!
  let fullLedge = packedScene.banks.first { $0.id == packedLower.id }!
  let floorStart = area(packedFloor)
  let ledgeStart = area(fullLedge)
  let amount = area(packedScene.banks.first { $0.id == wide.id }!)
  precondition(packedScene.dismissWindow(wide.id))
  precondition(!packedScene.pendingWindowFalls.isEmpty)
  precondition(packedScene.flakes.count <= 14)
  precondition(packedScene.flakes.allSatisfy {
    $0.isWindowFall && abs($0.size.width * $0.size.height - 1.69 * $0.grainArea) < 0.001
  })
  for i in 1...360 {
    packedScene.update(1 + Double(i) / 60)
    precondition(packedScene.flakes.filter(\.isWindowFall).count <= 48)
  }
  precondition(packedScene.pendingWindowFalls.isEmpty && packedScene.flakes.isEmpty)
  precondition(abs(ledgeStart - area(fullLedge)) < 0.001)
  precondition(abs(area(packedFloor) - floorStart - amount) < 0.001)
  print("PASS: a wide dense roof carries its full visible mass in bounded waves past a full ledge into the floor")
}
