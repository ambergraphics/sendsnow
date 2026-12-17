import Cocoa
import SpriteKit

enum SnowmanSkin: Int, CaseIterable {
  case alpine, topHat, earmuffs

  var title: String {
    switch self {
    case .alpine: "Alpine"
    case .topHat: "Top Hat"
    case .earmuffs: "Earmuffs"
    }
  }
}

// Stack coordinates use the supporting window's left edge, not its visible
// ledge. A partially covered window can therefore reveal the same figure.
final class WinterExtras {
  var treeEnabled = false
  var snowmanSkin: SnowmanSkin? = .alpine {
    didSet {
      guard let snowmanSkin, oldValue != snowmanSkin else { return }
      for figure in figures {
        figure.skin = snowmanSkin
        figure.refreshHeadTexture()
      }
      if let carriedPreview, let carried {
        carried.refreshHeadTexture(in: carriedPreview)
      }
    }
  }
  private var remainingSkins = [SnowmanSkin]()
  private var lastRandomSkin: SnowmanSkin?

  private func nextSkin() -> SnowmanSkin {
    if let snowmanSkin { return snowmanSkin }
    if remainingSkins.isEmpty {
      remainingSkins = SnowmanSkin.allCases.shuffled()
      if remainingSkins.last == lastRandomSkin {
        remainingSkins.swapAt(0, remainingSkins.count - 1)
      }
    }
    let skin = remainingSkins.removeLast()
    lastRandomSkin = skin
    return skin
  }

  private var figures = [Figure]()
  private var tree: SKSpriteNode?
  private var iceTime = 0.0
  private var frost = [ObjectIdentifier: Frost]()
  private struct FlyingPart {
    let node: SKSpriteNode
    var velocity: CGVector
    let source: CGWindowID?
    let snowArea: CGFloat
  }
  private var flyingParts = [FlyingPart]()

  private final class Figure {
    let node = SKNode()
    let base: CGFloat
    var radii: [CGFloat]
    var packedSnow = [Int: CGFloat]()
    var anchor: CGWindowID
    var offset: CGFloat
    var fallSpeed: CGFloat = 0
    var falling = false
    var head: SKSpriteNode?
    var skin: SnowmanSkin

    init(base: CGFloat, bank: Bank, position: CGPoint, skin: SnowmanSkin, in scene: Snow) {
      self.base = base
      self.skin = skin
      radii = [base]
      node.position = position
      node.name = "snowman"
      node.zPosition = 4
      anchor = bank.id
      offset = position.x - (scene.frames[anchor]?.minX ?? 0)
      scene.addChild(node)
      draw()
    }

    func refreshHeadTexture(in preview: SKNode? = nil) {
      let head = preview == nil ? self.head : preview?.childNode(withName: "head") as? SKSpriteNode
      head?.texture = WinterArt.head(for: skin)
    }

    func draw() {
      node.removeAllChildren()
      head = nil
      let shadow = SKShapeNode(ellipseOf: CGSize(width: base * 2.15, height: base * 0.36))
      shadow.fillColor = NSColor(srgbRed: 0.09, green: 0.32, blue: 0.57, alpha: 0.22)
      shadow.strokeColor = .clear
      node.addChild(shadow)
      var y: CGFloat = 0
      for (i, r) in radii.enumerated() {
        let face = i > 0 && i == radii.count - 1
        let chest = radii.count - 2
        let texture =
          face ? WinterArt.head(for: skin)
            : (i == chest && radii.count > 1 ? WinterArt.coat : WinterArt.bare)
        let part = SKSpriteNode(texture: texture)
        part.size = CGSize(width: r * 3.6, height: r * 3.6)
        y += r * 0.86
        part.position.y = y
        part.zPosition = CGFloat(i + 1)
        node.addChild(part)
        if face {
          part.name = "head"
          head = part
        }
        y += r * 0.78
      }
    }
  }

  private final class Frost {
    let node = SKShapeNode()
    var age: Double = 0
    init(_ bank: Bank) {
      node.strokeColor = .clear
      node.fillColor = NSColor(srgbRed: 0.76, green: 0.89, blue: 1, alpha: 0.75)
      bank.node.addChild(node)
    }
    func update(_ bank: Bank, interval: Double) {
      age += interval
      guard age >= 12 else { return }
      let growth = min(1, (age - 12) / 65)
      let path = CGMutablePath()
      for i in stride(from: 3, to: bank.heights.count - 2, by: 7) {
        let depth = bank.heights[i]
        guard depth > 3 else { continue }
        let x = bank.step * CGFloat(i)
        let length = growth * (depth - 2) * (1.8 + 0.9 * sin(CGFloat(i) * 2.37))
        path.move(to: CGPoint(x: x - 2.6, y: 0))
        path.addQuadCurve(
          to: CGPoint(x: x, y: -length), control: CGPoint(x: x - 0.8, y: -length * 0.38))
        path.addQuadCurve(
          to: CGPoint(x: x + 2.6, y: 0), control: CGPoint(x: x + 1.4, y: -length * 0.28))
        path.closeSubpath()
      }
      node.path = path
    }
  }

  func clear() {
    carried = nil
    carriedPreview = nil
    detachedTier = nil
    protected.removeAll()
    figures.forEach { $0.node.removeFromParent() }
    figures.removeAll()
    flyingParts.forEach { $0.node.removeFromParent() }
    flyingParts.removeAll()
    frost.values.forEach { $0.node.removeFromParent() }
    frost.removeAll()
    tree?.removeFromParent()
    tree = nil
  }

  func hasFigure(near x: CGFloat, on bank: Bank) -> Bool {
    stackHeight(near: x, on: bank) > 0
  }
  func stackHeight(near x: CGFloat, on bank: Bank) -> Int {
    figures.first {
      $0.anchor == bank.id && !$0.falling && !$0.node.isHidden
        && abs($0.node.position.x - x) < $0.base + 12
    }?.radii.count ?? 0
  }
  func place(at point: CGPoint, radius: CGFloat, on bank: Bank, in scene: Snow) {
    let x = min(bank.edge.maxX, max(bank.edge.minX, point.x))
    let existing = figures.filter {
      $0.anchor == bank.id && !$0.falling && !$0.node.isHidden
        && abs($0.node.position.x - x) < $0.base + radius
    }.min { abs($0.node.position.x - x) < abs($1.node.position.x - x) }
    if let f = existing {
      guard f.radii.count < 3 else { return }
      let previous = f.radii.last ?? f.base
      f.radii.append(min(previous * 0.82, max(radius, previous * 0.67)))
      f.draw()
      return
    }
    let y = bank.edge.minY + bank.heights[bank.index(x)] * 0.7
    addSnowball(at: CGPoint(x: x, y: y), radius: max(12, radius), on: bank, in: scene)
  }

  func stackPackedBall(at point: CGPoint, radius: CGFloat, snowArea: CGFloat,
                       canStart: Bool, allowSideContact: Bool, in scene: Snow) -> Bool {
    let nearby = figures.filter { figure in
      guard !figure.node.isHidden, !figure.falling, figure.radii.count < 3,
            figure.anchor != 0, figure.anchor != UInt32.max,
            let topRadius = figure.radii.last, support(for: figure, in: scene) != nil else { return false }
      let center = CGPoint(x: figure.node.position.x, y: figure.node.position.y
        + figure.radii.dropLast().reduce(0, +) * 1.64 + topRadius * 0.86)
      return Self.canLowerBall(at: point, radius: radius, onto: center, radius: topRadius)
        || (allowSideContact && overlaps(figure, point, radius + 5))
    }.min { abs($0.node.position.x - point.x) < abs($1.node.position.x - point.x) }
    if let nearby {
      addPackedTier(radius: radius, snowArea: snowArea, to: nearby)
      return true
    }
    guard canStart, let roof = scene.banks.filter({
      $0.id != 0 && $0.id != UInt32.max && $0.edge.minX <= point.x && point.x <= $0.edge.maxX
        && abs(point.y - radius - $0.edge.minY - $0.surfaceHeight($0.index(point.x))) < 14
    }).max(by: { $0.edge.minY < $1.edge.minY }) else { return false }
    let y = roof.edge.minY + roof.surfaceHeight(roof.index(point.x)) * 0.7
    let base = addSnowball(at: CGPoint(x: point.x, y: y), radius: radius, on: roof, in: scene)
    base.packedSnow[0] = snowArea
    return true
  }

  static func canLowerBall(at point: CGPoint, radius: CGFloat,
                           onto center: CGPoint, radius below: CGFloat) -> Bool {
    let gap = point.y - radius - (center.y + below)
    return point.y >= center.y && gap <= 17
      && abs(point.x - center.x) <= max(15, min(radius, below) * 0.7 + 7)
  }

  func joinPackedBalls(baseAt point: CGPoint, baseRadius: CGFloat, baseArea: CGFloat,
                       upperRadius: CGFloat, upperArea: CGFloat, on roof: Bank, in scene: Snow) {
    let y = roof.edge.minY + roof.surfaceHeight(roof.index(point.x)) * 0.7
    let base = addSnowball(at: CGPoint(x: point.x, y: y), radius: baseRadius, on: roof, in: scene)
    base.packedSnow[0] = baseArea
    addPackedTier(radius: upperRadius, snowArea: upperArea, to: base)
  }

  private func addPackedTier(radius: CGFloat, snowArea: CGFloat, to figure: Figure) {
    figure.packedSnow[figure.radii.count] = snowArea
    figure.radii.append(min((figure.radii.last ?? figure.base) * 0.82, radius))
    figure.draw()
  }

  @discardableResult
  private func addSnowball(at point: CGPoint, radius: CGFloat, on bank: Bank, in scene: Snow) -> Figure {
    if figures.count >= 40 { figures.removeFirst().node.removeFromParent() }
    let figure = Figure(base: min(40, max(8, radius)), bank: bank, position: point, skin: nextSkin(), in: scene)
    figures.append(figure)
    return figure
  }

  func buildSnowman(on bank: Bank, in scene: Snow) {
    let position = [0.50, 0.28, 0.72, 0.16, 0.84]
      .map { bank.edge.minX + bank.edge.width * $0 }
      .first { !hasFigure(near: $0, on: bank) } ?? bank.edge.midX
    for radius in [24.0, 19, 15] {
      place(at: CGPoint(x: position, y: bank.edge.minY), radius: radius, on: bank, in: scene)
    }
  }

  // The actual stacked circles, excluding transparent texture margins.
  private func overlaps(_ figure: Figure, _ point: CGPoint, _ radius: CGFloat) -> Bool {
    var y = figure.node.position.y
    for r in figure.radii {
      y += r * 0.86
      if hypot(point.x - figure.node.position.x, point.y - y) < radius + r { return true }
      y += r * 0.78
    }
    return false
  }

  func figureRect(at p: CGPoint) -> CGRect? {
    guard
      let f = figures.last(where: {
        !$0.node.isHidden && !$0.falling && $0.radii.count >= 2 && overlaps($0, p, 2)
      }),
      p.y > f.node.position.y + 10
    else { return nil }
    return CGRect(
      x: f.node.position.x - f.base - 2, y: f.node.position.y + 9, width: f.base * 2 + 4,
      height: f.radii.reduce(0, +) * 1.64)
  }
  private var carried: Figure?
  private weak var carriedPreview: SKNode?
  private var detachedTier: (figure: Figure, index: Int, radius: CGFloat, packedArea: CGFloat?)?
  private var protected = Set<ObjectIdentifier>()
  func takeTopTier(at point: CGPoint) -> (center: CGPoint, radius: CGFloat, area: CGFloat)? {
    guard detachedTier == nil else { return nil }
    for figure in figures.reversed() where !figure.node.isHidden && !figure.falling
      && figure.radii.count >= 2 && figure.anchor != 0 && figure.anchor != UInt32.max {
      let radius = figure.radii.last!
      let center = CGPoint(x: figure.node.position.x, y: figure.node.position.y
        + figure.radii.dropLast().reduce(0, +) * 1.64 + radius * 0.86)
      guard hypot(point.x - center.x, point.y - center.y) <= radius + 2 else { continue }
      let index = figure.radii.count - 1
      let area = figure.packedSnow.removeValue(forKey: index)
      detachedTier = (figure, index, radius, area)
      figure.radii.removeLast()
      figure.draw()
      return (center, radius, area ?? 2.7 * radius)
    }
    return nil
  }

  func finishTopTier(restore: Bool, addTier: Bool = false) {
    guard let tier = detachedTier else { return }
    detachedTier = nil
    guard restore, figures.contains(where: { $0 === tier.figure }),
          tier.figure.radii.count == tier.index else { return }
    tier.figure.radii.append(tier.radius)
    tier.figure.packedSnow[tier.index] = tier.packedArea
    if addTier && tier.figure.radii.count == 2 {
      tier.figure.radii.append(tier.radius * 0.79)
    }
    tier.figure.draw()
  }

  func lift(at point: CGPoint, onto body: SKSpriteNode) -> CGFloat? {
    guard
      let f = figures.last(where: {
        !$0.node.isHidden && !$0.falling && $0.radii.count >= 2 && overlaps($0, point, 2)
      })
    else { return nil }
    carried = f
    f.node.isHidden = true
    let copy = f.node.copy() as! SKNode
    copy.isHidden = false
    copy.name = "passenger"
    copy.position = CGPoint(x: 0, y: -f.radii.reduce(0, +) * 0.82)
    body.addChild(copy)
    carriedPreview = copy
    return f.base
  }
  func restorePassenger(addTier: Bool = false) {
    guard let f = carried else { return }
    f.node.isHidden = false
    if addTier && f.radii.count == 2 {
      f.radii.append(f.radii[1] * 0.79)
      f.draw()
    }
    carried = nil
    carriedPreview = nil
  }
  func arm(at point: CGPoint, radius: CGFloat) {
    if let f = carried {
      figures.removeAll { $0 === f }
      f.node.removeFromParent()
      carried = nil
      carriedPreview = nil
    }
    protected = Set(figures.filter { overlaps($0, point, radius) }.map(ObjectIdentifier.init))
  }
  func hit(at point: CGPoint, radius: CGFloat, in scene: Snow, velocity: CGVector) -> Bool {
    hit(from: point, to: point, radius: radius, in: scene, velocity: velocity) != nil
  }

  func hit(from start: CGPoint, to end: CGPoint, radius: CGFloat,
           in scene: Snow, velocity: CGVector) -> CGPoint? {
    let dx = end.x - start.x
    let dy = end.y - start.y
    let lengthSquared = dx * dx + dy * dy
    var closest: CGFloat = .infinity
    var target: Figure?
    for f in figures where !f.node.isHidden && !f.falling && f.radii.count >= 2 {
      let key = ObjectIdentifier(f)
      if protected.contains(key) {
        if !overlaps(f, end, radius + 8) { protected.remove(key) }
        continue
      }
      var y = f.node.position.y
      for tierRadius in f.radii {
        y += tierRadius * 0.86
        let xDistance = f.node.position.x - start.x
        let yDistance = y - start.y
        y += tierRadius * 0.78
        let reach = radius + tierRadius
        let separation = xDistance * xDistance + yDistance * yDistance - reach * reach
        let fraction: CGFloat
        if separation <= 0 {
          fraction = 0
        } else {
          let along = xDistance * dx + yDistance * dy
          let discriminant = along * along - lengthSquared * separation
          guard lengthSquared > 0, along > 0, discriminant >= 0 else { continue }
          fraction = separation / (along + sqrt(discriminant))
        }
        if fraction <= 1 && fraction < closest {
          closest = fraction
          target = f
        }
      }
    }
    guard let target else { return nil }
    breakApart(target, in: scene, velocity: velocity, shaken: false)
    figures.removeAll { $0 === target }
    return CGPoint(x: start.x + closest * dx, y: start.y + closest * dy)
  }

  @discardableResult
  func shakeWindows(_ impulses: [CGWindowID: CGVector], in scene: Snow) -> Bool {
    guard !impulses.isEmpty, !scene.reduced else { return false }
    let before = flyingParts.count
    let dislodged = figures.filter { $0 !== carried && !$0.falling && impulses[$0.anchor] != nil }
    for figure in dislodged {
      guard let impulse = impulses[figure.anchor] else { continue }
      breakApart(figure, in: scene, velocity: impulse, shaken: true)
    }
    figures.removeAll { $0.node.parent == nil }
    return flyingParts.count > before
  }

  private func breakApart(_ figure: Figure, in scene: Snow, velocity: CGVector, shaken: Bool) {
    if !scene.reduced && !figure.node.isHidden {
      let parts = figure.node.children.compactMap { $0 as? SKSpriteNode }
      for (index, part) in parts.enumerated() where flyingParts.count < 36 {
        let origin = CGPoint(x: figure.node.position.x, y: figure.node.position.y + part.position.y)
        part.removeFromParent()
        part.position = origin
        part.zPosition = 9
        scene.addChild(part)
        let spread = (CGFloat(index) - CGFloat(parts.count - 1) / 2) * 70
        let carry = min(200, max(-200, velocity.dx * (shaken ? 0.16 : 0.23)))
        let vx = carry + spread + .random(in: -14...14)
        let vy: CGFloat = shaken ? .random(in: -72 ... -25) : 100 + 31 * CGFloat(index) + .random(in: 0...45)
        let radius = part.size.width / 3.6
        var snowArea = figure.packedSnow[index] ?? 2.7 * radius
        if shaken {
          // A piece starts shedding from its edge while its core is still in flight.
          for side: CGFloat in [-1, 1] {
            let point = CGPoint(x: origin.x + side * radius * 0.76,
                                y: origin.y + .random(in: -0.5...0.6) * radius)
            let area = snowArea * 0.06
            guard scene.remainingGrainBudget > (scene.quiet ? 7 : 14),
                  point.x >= 0, point.x <= scene.size.width,
                  let chip = scene.spawnGrain(at: point, area: area, source: figure.anchor)
            else { continue }
            chip.vx = vx * 0.65 + side * .random(in: 35...85)
            chip.vy = vy - .random(in: 25...70)
            snowArea -= area
          }
        }
        flyingParts.append(FlyingPart(node: part, velocity: CGVector(dx: vx, dy: vy),
                                      source: shaken ? figure.anchor : nil, snowArea: snowArea))
      }
    }
    protected.remove(ObjectIdentifier(figure))
    figure.node.removeFromParent()
  }

  private func support(for figure: Figure, in scene: Snow) -> (Bank, CGFloat)? {
    let x = (scene.frames[figure.anchor]?.minX ?? 0) + figure.offset
    guard let bank = scene.banks.first(where: {
      $0.id == figure.anchor && x >= $0.edge.minX
        && (x < $0.edge.maxX || (x == $0.edge.maxX && !$0.continuesRight))
    }) else { return nil }
    return (bank, x)
  }

  func positionAnchoredFigures(in scene: Snow) {
    for f in figures where f !== carried && !f.falling {
      if let (b, x) = support(for: f, in: scene) {
        f.node.isHidden = false
        f.node.position = CGPoint(x: x, y: b.edge.minY + b.surface(x - b.edge.minX) * 0.7)
      } else {
        f.node.isHidden = scene.onScreenWindowIDs.contains(f.anchor)
        f.falling = !f.node.isHidden
      }
    }
  }

  func transferAnchoredFigures(from scene: Snow, among scenes: [Snow]) {
    var moved = Set<ObjectIdentifier>()
    for figure in figures where figure !== carried && figure.node.isHidden && !figure.falling {
      guard let target = scenes.first(where: { $0 !== scene && support(for: figure, in: $0) != nil }),
            target.extras.figures.count < 40 else { continue }
      let key = ObjectIdentifier(figure)
      moved.insert(key)
      if protected.remove(key) != nil { target.extras.protected.insert(key) }
      figure.node.removeFromParent()
      target.addChild(figure.node)
      target.extras.figures.append(figure)
      target.extras.positionAnchoredFigures(in: target)
    }
    if !moved.isEmpty { figures.removeAll { moved.contains(ObjectIdentifier($0)) } }
  }

  private func crumble(_ part: FlyingPart, at x: CGFloat, on bank: Bank, in scene: Snow) {
    let localX = x - bank.edge.minX
    let contact = bank.edge.minY + bank.surface(localX)
    let strength = min(1, abs(part.velocity.dy) / 650)
    let count = min(scene.remainingGrainBudget, 3 + Int(strength * 5))
    var snow = part.snowArea
    let chipArea = snow * 0.46 / CGFloat(max(1, count))
    for i in 0..<count {
      let direction: CGFloat = i.isMultiple(of: 2) ? -1 : 1
      let point = CGPoint(x: x, y: contact + .random(in: 2...6))
      guard let chip = scene.spawnGrain(at: point, area: chipArea, source: bank.id,
                                       canLandOnSource: true) else { break }
      snow -= chipArea
      chip.vx = part.velocity.dx * 0.24 + direction * .random(in: 35...105) * (0.55 + strength)
      chip.vy = .random(in: 38...115) * (0.55 + strength)
    }
    bank.deposit(snow, at: localX)
    bank.redraw()
  }

  func step(_ dt: Double, in scene: Snow) {
    if !scene.piles && (!figures.isEmpty || !frost.isEmpty) { clear() }
    if treeEnabled && tree == nil {
      let pine = SKSpriteNode(texture: WinterArt.tree)
      pine.size = CGSize(width: 100, height: 135)
      pine.position = CGPoint(x: 76, y: 72)
      pine.zPosition = 2
      scene.addChild(pine)
      tree = pine
    } else if !treeEnabled && tree != nil {
      tree?.removeFromParent()
      tree = nil
    }
    if !scene.smoothWindowCaps { iceTime += dt }
    if !scene.smoothWindowCaps && iceTime > 0.8 {
      let live = Set(scene.banks.map { ObjectIdentifier($0) })
      frost = frost.filter { live.contains($0.key) && $0.value.node.parent != nil }
      for bank in scene.banks where bank.id != 0 {
        let key = ObjectIdentifier(bank)
        if frost[key] == nil { frost[key] = Frost(bank) }
        frost[key]?.update(bank, interval: iceTime)
      }
      iceTime = 0
    }
    positionAnchoredFigures(in: scene)
    for f in figures where f !== carried && f.falling {
      f.fallSpeed += dt * 1300
      let p = f.node.position
      let nextY = scene.reduced ? -1 : p.y - f.fallSpeed * dt
      let landing = scene.banks.filter {
        p.x >= $0.edge.minX && p.x <= $0.edge.maxX && $0.edge.minY <= p.y && $0.edge.minY >= nextY
      }.max { $0.edge.minY < $1.edge.minY }
      if let b = landing {
        f.anchor = b.id
        f.offset = p.x - (scene.frames[b.id]?.minX ?? 0)
        f.node.position.y = b.edge.minY
        f.fallSpeed = 0
        f.falling = false
      } else {
        f.node.position.y = nextY
      }
    }
    figures.removeAll {
      if $0.node.position.y < -250 {
        $0.node.removeFromParent()
        return true
      }
      return false
    }
    // The broken cores settle as loose snow and a short spray of fragments.
    var airborne = [FlyingPart]()
    for var part in flyingParts {
      part.velocity.dy -= dt * 1100
      let node = part.node
      let old = node.position
      let next = CGPoint(x: old.x + part.velocity.dx * dt, y: old.y + part.velocity.dy * dt)
      let radius = node.size.width / 3.6
      if let (bank, x) = scene.roofHit(
          from: CGPoint(x: old.x, y: old.y - radius),
          to: CGPoint(x: next.x, y: next.y - radius), excluding: part.source)
      {
        crumble(part, at: x, on: bank, in: scene)
        node.removeFromParent()
        continue
      }
      node.position = next
      node.zRotation -= dt * part.velocity.dx * 0.035
      if next.y < -60 || next.x < -90 || next.x > scene.size.width + 90 {
        node.removeFromParent()
      } else {
        airborne.append(part)
      }
    }
    flyingParts = airborne
  }
}

private enum WinterArt {
  // Paint at high resolution only once. SpriteKit reuses the same textures for
  // all sizes, including the detached, spinning head.
  private static func color(_ rgb: Int) -> NSColor {
    NSColor(
      srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
      blue: CGFloat(rgb & 255) / 255, alpha: 1)
  }
  private static func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ tint: Int) {
    color(tint).setFill()
    NSBezierPath(ovalIn: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)).fill()
  }
  private static func polygon(_ points: [CGPoint], _ tint: Int) {
    let path = NSBezierPath()
    path.move(to: points[0])
    for p in points.dropFirst() { path.line(to: p) }
    path.close()
    color(tint).setFill()
    path.fill()
  }
  private static let alpine = sphere(face: true, buttons: false)
  private static let topHat = sphere(face: true, buttons: false, skin: .topHat)
  private static let earmuffs = sphere(face: true, buttons: false, skin: .earmuffs)
  static let coat = sphere(face: false, buttons: true)
  static let bare = sphere(face: false, buttons: false)

  static func head(for skin: SnowmanSkin) -> SKTexture {
    switch skin {
    case .alpine: alpine
    case .topHat: topHat
    case .earmuffs: earmuffs
    }
  }

  // Components share a 100 pt snow core centered on (90,90). Changing the
  // costume never changes the collision radius or the figure's anchor.
  private static func sphere(face: Bool, buttons: Bool, skin: SnowmanSkin = .alpine) -> SKTexture {
    let image = NSImage(size: NSSize(width: 180, height: 180), flipped: false) { _ in
      if buttons {
        for sign: CGFloat in [-1, 1] {
          func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: 90 + sign * x, y: y + (sign < 0 ? 5 : 0))
          }
          let limb = [point(32, 90), point(50, 101), point(63, 104), point(81, 121)]
          line(limb, 5.3, 0x664139)
          line([point(68, 109), point(67, 124)], 3.3, 0x664139)
          line([point(74, 114), point(85, 113)], 2.8, 0x664139)
          line([point(47, 102), point(63, 105), point(80, 122)], 1.9, 0xCE9565)
          line([point(47, 104), point(59, 107)], 3.2, 0xFFFAE9)
          let tip = point(81, 122)
          oval(tip.x, tip.y, 6, 3.5, 0xFFFAE9)
        }
      }
      snowCore(face: face)
      if buttons {
        for (x, y) in [(91.0, 99.0), (93.0, 79.0)] { coal(x, y, 5.6) }
      }
      if face {
        scarf(for: skin)
        for x: CGFloat in [72, 110] { coal(x, 94, 5.4) }
        for x: CGFloat in [58, 125] {
          let blush = CGPoint(x: x, y: 80)
          NSGradient(colors: [
            color(0xFF8580).withAlphaComponent(0.88), color(0xFFA38F).withAlphaComponent(0),
          ])!.draw(fromCenter: blush, radius: 0, toCenter: blush, radius: 13, options: [])
        }
        smile(for: skin)
        let carrot = NSBezierPath()
        carrot.move(to: CGPoint(x: 90, y: 92))
        carrot.curve(
          to: CGPoint(x: 116, y: 78), controlPoint1: CGPoint(x: 99, y: 92),
          controlPoint2: CGPoint(x: 110, y: 84))
        carrot.curve(
          to: CGPoint(x: 89, y: 76), controlPoint1: CGPoint(x: 114, y: 75),
          controlPoint2: CGPoint(x: 101, y: 74))
        carrot.curve(
          to: CGPoint(x: 90, y: 92), controlPoint1: CGPoint(x: 80, y: 77),
          controlPoint2: CGPoint(x: 82, y: 91))
        withShadow(1.7, -2.5) { gradient(carrot, [0xBE3713, 0xFF7917, 0xFFD269], 73) }
        line([CGPoint(x: 89, y: 89), CGPoint(x: 95, y: 88)], 1.9, 0xFFE2A3)
        switch skin {
        case .alpine: hat()
        case .topHat: stovepipeHat()
        case .earmuffs: earWarmers()
        }
      }
      return true
    }
    return SKTexture(image: image)
  }
  private static func smile(for skin: SnowmanSkin) {
    let mouth = NSBezierPath()
    let open = skin == .alpine
    let left = CGPoint(x: 76, y: 74)
    let right = CGPoint(x: 102, y: 76)
    mouth.move(to: left)
    mouth.curve(to: right, controlPoint1: CGPoint(x: 84, y: 67),
                controlPoint2: CGPoint(x: 96, y: 70))
    if open {
      mouth.curve(to: left, controlPoint1: CGPoint(x: 96, y: 54),
                  controlPoint2: CGPoint(x: 84, y: 54))
      mouth.close()
      gradient(mouth, [0x512A27, 0x6E332B], 90)
      NSGraphicsContext.saveGraphicsState()
      mouth.addClip()
      oval(88, 63, 13, 7, 0xF38F78)
      NSGraphicsContext.restoreGraphicsState()
    } else {
      mouth.lineWidth = 2.8
      mouth.lineCapStyle = .round
      color(0x51332D).setStroke()
      mouth.stroke()
    }
  }
  private static func line(_ points: [CGPoint], _ width: CGFloat, _ tint: Int, _ alpha: CGFloat = 1)
  {
    let p = NSBezierPath()
    p.move(to: points[0])
    for next in points.dropFirst() { p.line(to: next) }
    p.lineWidth = width
    p.lineCapStyle = .round
    p.lineJoinStyle = .round
    color(tint).withAlphaComponent(alpha).setStroke()
    p.stroke()
  }
  private static func withShadow(_ blur: CGFloat, _ offset: CGFloat, _ action: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = color(0x152B54).withAlphaComponent(0.40)
    shadow.shadowOffset = CGSize(width: 1, height: offset)
    shadow.shadowBlurRadius = blur
    shadow.set()
    action()
    NSGraphicsContext.restoreGraphicsState()
  }
  private static func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat)
    -> NSBezierPath
  {
    NSBezierPath(ovalIn: CGRect(x: x - w * 0.5, y: y - h * 0.5, width: w, height: h))
  }
  private static func gradient(_ p: NSBezierPath, _ stops: [Int], _ angle: CGFloat) {
    NSGradient(colors: stops.map(color))!.draw(in: p, angle: angle)
  }
  private static func coal(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
    oval(x, y - 1, r * 2.35, r * 2.5, 0xA7BED1)
    NSGradient(colors: [color(0x555362), color(0x191727), color(0x050F1E)])!.draw(
      in: ellipse(x, y, r * 2, r * 2.18), relativeCenterPosition: CGPoint(x: -0.32, y: 0.46))
    oval(x - r * 0.28, y + r * 0.43, r * 0.53, r * 0.53, 0xFFFFFF)
  }
  private static func snowCore(face: Bool) {
    let disc = NSBezierPath()
    for i in 0..<132 {
      let a = CGFloat(i) * CGFloat.pi / 66
      let r = 50 + 0.64 * cos(13 * a) + 0.9 * sin(5 * a) + 0.42 * sin(39 * a)
      let point = CGPoint(x: 90 + r * cos(a), y: 90 + r * sin(a) * 0.98)
      if i == 0 { disc.move(to: point) } else { disc.line(to: point) }
    }
    disc.close()
    withShadow(5, -3) {
      NSGradient(colors: [
        color(0xFFF9E5), color(0xFFF4E8), color(0xDBDEE9), color(0x879ED2), color(0xBACCE5),
      ])!.draw(in: disc, relativeCenterPosition: CGPoint(x: -0.54, y: 0.44))
    }
    NSGraphicsContext.saveGraphicsState()
    disc.addClip()
    if !face {
      NSGradient(colors: [
        color(0x15387C).withAlphaComponent(0.43), color(0x183E83).withAlphaComponent(0),
      ])!.draw(
        fromCenter: CGPoint(x: 94, y: 136), radius: 11, toCenter: CGPoint(x: 94, y: 136),
        radius: 54, options: [.drawsBeforeStartingLocation])
    }
    // Broad, overlapping flecks reproduce the warm impasto highlights and
    // cool shadow side of the illustrated snowman on the landing page.
    var seed: UInt32 = face ? 83 : 5
    func random() -> CGFloat {
      seed = 1_664_525 &* seed &+ 1_013_904_223
      return CGFloat(seed) / 4_294_967_296
    }
    for i in 0..<(face ? 110 : 210) {
      let x = 40 + random() * 100
      let y = 40 + random() * 100
      let width = 3 + random() * 7
      let height = 1.8 + random() * 4.2
      let light = i % 4 != 0
      let warm = x < 82
      let tint = light ? (warm ? 0xFFF6D6 : 0xF3F4FF) : (warm ? 0xCC9C89 : 0x5C76A9)
      let dab = NSBezierPath()
      dab.move(to: CGPoint(x: x - width * 0.5, y: y))
      dab.curve(to: CGPoint(x: x + width * 0.53, y: y + height * 0.28),
                controlPoint1: CGPoint(x: x - width * 0.16, y: y + height),
                controlPoint2: CGPoint(x: x + width * 0.35, y: y + height * 0.88))
      dab.curve(to: CGPoint(x: x - width * 0.5, y: y),
                controlPoint1: CGPoint(x: x + width * 0.25, y: y - height * 0.65),
                controlPoint2: CGPoint(x: x - width * 0.25, y: y - height * 0.45))
      dab.close()
      color(tint).withAlphaComponent(light ? 0.38 : 0.18).setFill()
      dab.fill()
    }
    for i in 0..<310 {
      let x = 40 + random() * 100
      let y = 40 + random() * 100
      let d = 0.6 + random() * 1.7
      let light = i % 3 != 0
      color(light ? 0xFFFFFF : 0x507EAE).withAlphaComponent(light ? 0.58 : 0.14).setFill()
      ellipse(x, y, d, d).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
  }
  private static func scarf(for skin: SnowmanSkin) {
    let tailColors: [Int]
    let bandColors: [Int]
    let fringe: Int
    let thread: Int
    switch skin {
    case .alpine:
      tailColors = [0x8B1424, 0xEB512C, 0xAD251F]
      bandColors = [0x8C2420, 0xFF7340, 0xCF3927, 0x99231C, 0x611E22]
      fringe = 0xA72D22
      thread = 0xFFF0CA
    case .topHat:
      tailColors = [0x7C3A10, 0xFFBF57, 0xB75D19]
      bandColors = [0x943F17, 0xFFCC68, 0xE98A2F, 0x9C511A, 0x61341D]
      fringe = 0xAA571B
      thread = 0xFFF0B7
    case .earmuffs:
      tailColors = [0x9F8163, 0xFFF2D0, 0xDDB587]
      bandColors = [0xA78D70, 0xFFF2D0, 0xE9D1A5, 0xB58E68, 0x805F50]
      fringe = 0xC59E77
      thread = 0xA74338
    }
    withShadow(3, -3) {
      let tail = NSBezierPath()
      tail.move(to: CGPoint(x: 65, y: 55))
      tail.curve(
        to: CGPoint(x: 37, y: 19), controlPoint1: CGPoint(x: 58, y: 36),
        controlPoint2: CGPoint(x: 50, y: 42))
      tail.line(to: CGPoint(x: 53, y: 10))
      tail.curve(
        to: CGPoint(x: 81, y: 49), controlPoint1: CGPoint(x: 61, y: 31),
        controlPoint2: CGPoint(x: 73, y: 24))
      tail.close()
      NSGraphicsContext.saveGraphicsState()
      if skin == .alpine {
        let mirror = NSAffineTransform()
        mirror.translateX(by: 180, yBy: 0)
        mirror.scaleX(by: -1, yBy: 1)
        mirror.concat()
      }
      gradient(tail, tailColors, -15)
      for j in 0..<5 {
        let q = CGFloat(j) * 3.2
        line([CGPoint(x: 39 + q, y: 19 - q / 2), CGPoint(x: 36 + q, y: 13 - q / 2)], 2.8, fringe)
      }
      line([CGPoint(x: 41, y: 24), CGPoint(x: 56, y: 16)], 3, thread)
      NSGraphicsContext.restoreGraphicsState()
      let band = NSBezierPath()
      band.move(to: CGPoint(x: 46, y: 63))
      band.curve(
        to: CGPoint(x: 135, y: 62), controlPoint1: CGPoint(x: 65, y: 58),
        controlPoint2: CGPoint(x: 110, y: 52))
      band.curve(
        to: CGPoint(x: 135, y: 43), controlPoint1: CGPoint(x: 145, y: 62),
        controlPoint2: CGPoint(x: 145, y: 49))
      band.curve(
        to: CGPoint(x: 45, y: 45), controlPoint1: CGPoint(x: 109, y: 31),
        controlPoint2: CGPoint(x: 71, y: 34))
      band.curve(
        to: CGPoint(x: 46, y: 63), controlPoint1: CGPoint(x: 35, y: 50),
        controlPoint2: CGPoint(x: 38, y: 61))
      gradient(band, bandColors, -8)
      for x: CGFloat in [57, 63, 69, 111, 117, 123] {
        let y = 39 + (x - 90) * (x - 90) * 0.005
        for stitch in 0..<3 {
          let start = y + CGFloat(stitch) * 4.6
          line([CGPoint(x: x, y: start), CGPoint(x: x + 1.6, y: start + 2.5)],
               2.2, thread, 0.88)
        }
      }
    }
  }
  private static func stovepipeHat() {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let angle = NSAffineTransform()
    angle.translateX(by: 90, yBy: 118)
    angle.rotate(byDegrees: -8)
    angle.translateX(by: -90, yBy: -118)
    angle.concat()
    withShadow(3.2, -2.7) {
      let crown = NSBezierPath()
      crown.move(to: CGPoint(x: 62, y: 116))
      crown.line(to: CGPoint(x: 55, y: 164))
      crown.curve(to: CGPoint(x: 126, y: 164),
                  controlPoint1: CGPoint(x: 77, y: 173), controlPoint2: CGPoint(x: 104, y: 173))
      crown.line(to: CGPoint(x: 118, y: 116))
      crown.close()
      gradient(crown, [0x171C28, 0x565467, 0x282838, 0x10131E], 0)
      let band = NSBezierPath(roundedRect: CGRect(x: 61, y: 116, width: 58, height: 14),
                              xRadius: 3, yRadius: 3)
      gradient(band, [0x813922, 0xE09050, 0x76402A], 0)
      gradient(ellipse(90, 115, 113, 15), [0x101522, 0x565468, 0x222433], 81)
      line([CGPoint(x: 66, y: 160), CGPoint(x: 69, y: 134)], 2.5, 0xA99CAC, 0.55)
      oval(112, 124, 9.5, 8.5, 0xF9B25C)
      oval(110.5, 125.5, 3.2, 2.9, 0xFFF1B6)
    }
  }

  private static func earWarmers() {
    let band = NSBezierPath()
    band.move(to: CGPoint(x: 43, y: 108))
    band.curve(to: CGPoint(x: 90, y: 154),
               controlPoint1: CGPoint(x: 43, y: 139), controlPoint2: CGPoint(x: 60, y: 154))
    band.curve(to: CGPoint(x: 138, y: 108),
               controlPoint1: CGPoint(x: 120, y: 154), controlPoint2: CGPoint(x: 137, y: 139))
    band.lineCapStyle = .round
    withShadow(3, -2.5) {
      color(0x224D54).setStroke()
      band.lineWidth = 9
      band.stroke()
      color(0xA2E3CA).setStroke()
      band.lineWidth = 4
      band.stroke()
    }
    let pads: [(CGFloat, CGFloat)] = [(42, 105), (138, 106)]
    for (x, y) in pads {
      withShadow(3, -2.5) {
        gradient(ellipse(x, y, 34, 39), [0x214C59, 0x51AE9F, 0xB1F7D6], 73)
      }
      gradient(ellipse(x - 1, y + 2, 25, 30), [0x247C7E, 0x70D4B5, 0xC6FFE3], 65)
      for i in -1...1 {
        let offset = CGFloat(i) * 5
        line([CGPoint(x: x + offset - 1, y: y - 6), CGPoint(x: x + offset + 1, y: y + 9)],
             1.5, 0xE3FFF2, 0.67)
      }
    }
  }

  private static func hat() {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let tilt = NSAffineTransform()
    tilt.translateX(by: 90, yBy: 119)
    tilt.rotate(byDegrees: 7)
    tilt.translateX(by: -90, yBy: -119)
    tilt.concat()
    let crown = NSBezierPath()
    crown.move(to: CGPoint(x: 44, y: 116))
    crown.curve(
      to: CGPoint(x: 90, y: 158), controlPoint1: CGPoint(x: 45, y: 142),
      controlPoint2: CGPoint(x: 61, y: 162))
    crown.curve(
      to: CGPoint(x: 136, y: 116), controlPoint1: CGPoint(x: 122, y: 155),
      controlPoint2: CGPoint(x: 132, y: 147))
    crown.close()
    gradient(crown, [0x6E1E25, 0xE84B2D, 0xBD2A26, 0x851F27, 0x5B1927], -12)
    NSGraphicsContext.saveGraphicsState()
    crown.addClip()
    for j in -5...5 {
      let x = CGFloat(j) * 9
      line(
        [
          CGPoint(x: 90 + x, y: 124), CGPoint(x: 90 + x * 0.89, y: 140),
          CGPoint(x: 90 + x * 0.46, y: 156),
        ], 3.2, 0x601D26, 0.52)
      for y: CGFloat in [133, 138] {
        let tilt = (y - 124) * 0.008
        let center = 90 + x * (1 - tilt)
        line([CGPoint(x: center - 1.4, y: y), CGPoint(x: center, y: y - 2),
              CGPoint(x: center + 1.5, y: y + 0.4)], 1.8, 0xFFF2D0, 0.93)
      }
    }
    NSGraphicsContext.restoreGraphicsState()
    withShadow(4, -3) {
      let band = NSBezierPath(
        roundedRect: CGRect(x: 37, y: 108, width: 106, height: 22), xRadius: 9, yRadius: 9)
      gradient(band, [0x8D221D, 0xFF7951, 0xE1472A, 0xB53322, 0x742220], -6)
      for i in 0..<17 {
        let x = CGFloat(i) * 5.7 + 44
        line([CGPoint(x: x, y: 112), CGPoint(x: x + 1, y: 126)], 2.6, 0x7B281D, 0.53)
        line([CGPoint(x: x + 1.7, y: 114), CGPoint(x: x + 2.7, y: 125)], 1, 0xFFD191, 0.64)
      }
      NSGradient(colors: [color(0xFFFDF2), color(0xFFEAC1), color(0xAF9BAE)])!.draw(
        in: ellipse(82, 163, 26, 25), relativeCenterPosition: CGPoint(x: -0.27, y: 0.34))
    }
  }
  static let tree: SKTexture = {
    let image = NSImage(size: NSSize(width: 200, height: 270), flipped: false) { _ in
      oval(100, 10, 158, 16, 0xBEDCF0)
      color(0x775044).setFill()
      NSBezierPath(rect: CGRect(x: 86, y: 12, width: 28, height: 45)).fill()
      for i in 0..<3 {
        let y = CGFloat(35 + i * 54)
        let w = CGFloat(87 - i * 17)
        let ridge = NSBezierPath()
        ridge.move(to: CGPoint(x: 100 - w, y: y))
        ridge.curve(
          to: CGPoint(x: 100, y: y + 100), controlPoint1: CGPoint(x: 100 - w * 0.54, y: y + 35),
          controlPoint2: CGPoint(x: 93, y: y + 80))
        ridge.curve(
          to: CGPoint(x: 100 + w, y: y), controlPoint1: CGPoint(x: 107, y: y + 80),
          controlPoint2: CGPoint(x: 100 + w * 0.52, y: y + 35))
        ridge.curve(
          to: CGPoint(x: 100 - w, y: y), controlPoint1: CGPoint(x: 100 + w * 0.55, y: y - 17),
          controlPoint2: CGPoint(x: 100 - w * 0.55, y: y - 17))
        color([0x125566, 0x157A7D, 0x219D91][i]).setFill()
        ridge.fill()
        for j in -2...2 {
          let x = 100 + CGFloat(j) * w * 0.28
          let h = y + 27 - CGFloat(abs(j)) * 10
          oval(x, h, 12, 12, ((i + j) % 2 == 0) ? 0xFFD371 : 0xFF766B)
          oval(x - 2, h + 2, 4, 4, 0xFFF7D6)
        }
      }
      let star = (0..<10).map { i -> CGPoint in
        let a = CGFloat.pi / 2 + CGFloat(i) * CGFloat.pi / 5
        let r: CGFloat = i % 2 == 0 ? 21 : 10
        return CGPoint(x: 100 + r * cos(a), y: 238 + r * sin(a))
      }
      polygon(star, 0xFFD363)
      return true
    }
    return SKTexture(image: image)
  }()
}
