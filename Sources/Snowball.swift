import Cocoa
import SpriteKit

// The final flick matters more than the distance travelled while packing snow.
struct Flick {
  var samples: [(Double, CGPoint)] = []
  mutating func record(_ point: CGPoint, at time: Double) {
    samples.append((time, point))
    let cutoff = time - 0.085
    while samples.count > 2 && samples[1].0 <= cutoff { samples.removeFirst() }
    // Clip the first segment to the same 85 ms window even at sparse event rates.
    if samples.count > 1, samples[0].0 < cutoff, samples[1].0 > cutoff {
      let (a, p) = samples[0], (b, q) = samples[1]
      let u = (cutoff - a) / (b - a)
      samples[0] = (cutoff, CGPoint(x: p.x + (q.x - p.x) * u, y: p.y + (q.y - p.y) * u))
    }
  }
  var velocity: CGVector {
    guard let first = samples.first, let last = samples.last, last.0 > first.0 else { return .zero }
    let duration = max(0.012, last.0 - first.0)
    let dx = last.1.x - first.1.x
    let dy = last.1.y - first.1.y
    let scale = min(1.14 / duration, 2350 / max(1, hypot(dx, dy)))
    return CGVector(dx: dx * scale, dy: dy * scale)
  }
}

enum DesktopSnowGesture {
  case drag(from: CGPoint, to: CGPoint)
  case release(at: CGPoint, velocity: CGVector)
  case end
}

final class Snowball {
  enum Phase { case ready, held, parked, flying, settling }
  var phase = Phase.ready
  var velocity = CGVector.zero
  var radius: CGFloat = 19
  var spin: CGFloat = 0
  var flick = Flick()
  var cooldown: Double = 0
  var home = CGPoint.zero
  var offset = CGVector.zero
  let body: SKSpriteNode
  weak var grip: BallGrip?
  var visible = true
  weak var holder: BallGrip?
  private var scooped = false
  var stacksPackedBalls = false
  private var gatheredSnowArea: CGFloat = 0
  private var liftedPacked = false
  private weak var supportBank: Bank?
  private var supportX: CGFloat = 0
  private var droppedFromWindow: CGWindowID?
  private var compressionPoint = CGPoint.zero
  private var compressionLeft: Double = 0
  private static let compressionDuration: Double = 0.065
  private static let sendHoldDuration: Double = 0.35
  private var heldSince: Double = 0
  private var heldDuration: Double = 0
  private var activeMailGesture: ((Snowball, DesktopSnowGesture) -> Bool)?
  var waitingForMail = false
  private var parkedRadius: CGFloat = 0
  private var storedBalls = [Snowball]()
  var isDroppingFromWindow: Bool { phase == .flying && droppedFromWindow != nil }

  func containsPacked(_ point: CGPoint) -> Bool {
    phase == .parked && !waitingForMail
      && hypot(body.position.x - point.x, body.position.y - point.y) <= packedHitRadius
  }

  var packedHitRadius: CGFloat { radius + (stacksPackedBalls ? 5 : 1) }
  var canStartScoop: Bool {
    phase == .ready || (stacksPackedBalls && phase == .parked && !waitingForMail && storedBalls.count < 24)
  }

  func packedBall(at point: CGPoint) -> Snowball? {
    guard phase == .ready || phase == .parked else { return nil }
    if containsPacked(point) { return self }
    return storedBalls.reversed().first { $0.containsPacked(point) }
  }

  // The scene keeps one input/Send controller. Parked bodies keep their
  // own snow, rotation and support while that controller rolls another ball.
  private func transferPacked(to other: Snowball) {
    other.phase = .parked
    other.radius = radius
    other.gatheredSnowArea = gatheredSnowArea
    other.supportBank = supportBank
    other.supportX = supportX
    other.body.position = body.position
    other.body.size = body.size
    other.body.zRotation = body.zRotation
    other.body.isHidden = false
  }

  @discardableResult
  func prepareScoop(in scene: Snow) -> Bool {
    guard canStartScoop else { return false }
    if phase == .parked { storeCurrentBall(in: scene) }
    return true
  }

  private func storeCurrentBall(in scene: Snow) {
    let parked = Snowball()
    parked.stacksPackedBalls = true
    transferPacked(to: parked)
    parked.attach(scene)
    storedBalls.append(parked)
    reset()
  }

  func grabAvailableBall(_ point: CGPoint, at time: Double, in scene: Snow, grip: BallGrip) {
    guard let packed = packedBall(at: point) else { return }
    if packed !== self {
      guard !waitingForMail else { return }
      storedBalls.removeAll { $0 === packed }
      if phase == .parked { storeCurrentBall(in: scene) }
      packed.transferPacked(to: self)
      packed.body.removeFromParent()
    }
    grabPacked(point, at: time, grip: grip)
  }

  func stepStoredBalls(_ dt: Double, in scene: Snow) {
    for parked in storedBalls { parked.step(dt, in: scene) }
    storedBalls.removeAll { parked in
      guard parked.phase == .ready else { return false }
      parked.body.removeFromParent()
      return true
    }
  }

  func clearStoredBalls() {
    storedBalls.forEach { $0.body.removeFromParent() }
    storedBalls.removeAll()
  }

  private func joinParkedBall(in scene: Snow) -> Bool {
    let center = body.position
    let parked = storedBalls.filter { ball in
      guard ball.phase == .parked, ball.gatheredSnowArea > 0, let roof = ball.supportBank,
            roof.id != 0, roof.id != UInt32.max, scene.banks.contains(where: { $0 === roof })
      else { return false }
      return WinterExtras.canLowerBall(at: center, radius: radius, onto: ball.body.position, radius: ball.radius)
    }.min { abs($0.body.position.x - center.x) < abs($1.body.position.x - center.x) }
    guard let parked, let roof = parked.supportBank else { return false }
    scene.extras.joinPackedBalls(baseAt: parked.body.position, baseRadius: parked.radius,
                                baseArea: parked.gatheredSnowArea, upperRadius: radius,
                                upperArea: gatheredSnowArea, on: roof, in: scene)
    storedBalls.removeAll { $0 === parked }
    parked.body.removeFromParent()
    return true
  }

  func grabPacked(_ p: CGPoint, at time: Double, grip: BallGrip) {
    guard containsPacked(p) else { return }
    parkedRadius = radius
    liftedPacked = true
    holder = grip
    startPoint = body.position
    start(p, center: body.position, at: time)
  }

  func cancel(in scene: Snow) {
    guard phase == .held else { return }
    if liftedPacked {
      restoreGatheredSnow()
      radius = parkedRadius
      park(at: startPoint, in: scene)
    } else {
      reset()
    }
  }

  private func restoreGatheredSnow() {
    for (bank, i, amount) in removed {
      bank.heights[i] = max(bank.heights[i], amount)
      bank.dirty = true
    }
    removed.removeAll()
  }

  private func stopMailGesture() {
    let gesture = activeMailGesture
    activeMailGesture = nil
    _ = gesture?(self, .end)
  }

  private func updateMailGesture(at p: CGPoint, in scene: Snow) {
    guard liftedPacked, heldDuration >= Self.sendHoldDuration else { return }
    if stacksPackedBalls && activeMailGesture == nil,
       hypot(body.position.x - startPoint.x, body.position.y - startPoint.y) > 8 { return }
    if activeMailGesture == nil { activeMailGesture = scene.onDesktopSnow }
    _ = activeMailGesture?(self, .drag(from: startPoint, to: p))
  }

  private func park(at p: CGPoint, in scene: Snow) {
    stopMailGesture()
    removed.removeAll()
    liftedPacked = false
    phase = .parked
    holder?.window?.resignKey()
    holder = nil
    velocity = .zero
    body.position = p
    body.size = CGSize(width: radius * 2.18, height: radius * 2.18)
    body.isHidden = false
    supportBank = restingBank(under: p, in: scene)
    supportX = p.x - (supportBank?.edge.minX ?? 0)
    seatPacked(in: scene, dt: 0)
    grip?.needsDisplay = true
    scene.updatePresentationRate()
  }

  private func restingBank(under p: CGPoint, in scene: Snow) -> Bank? {
    scene.banks.filter {
      $0.edge.minX <= p.x && p.x <= $0.edge.maxX && $0.edge.minY <= p.y + 2
    }.max { $0.edge.minY < $1.edge.minY }
  }

  private func seatPacked(in scene: Snow, dt: Double) {
    if supportBank == nil || !scene.banks.contains(where: { $0 === supportBank }) {
      supportBank = restingBank(under: body.position, in: scene)
      supportX = body.position.x - (supportBank?.edge.minX ?? 0)
    }
    if let bank = supportBank {
      let x = min(bank.edge.maxX, max(bank.edge.minX, bank.edge.minX + supportX))
      let y = bank.edge.minY + bank.surfaceHeight(bank.index(x)) + radius
      let previous = body.position.y
      let targetY = y >= previous || scene.reduced ? y : max(y, previous - 650 * dt)
      body.position = CGPoint(x: x, y: targetY)
    } else {
      body.position.y = max(radius, body.position.y - 650 * dt)
    }
  }

  func updateWindowSupport(from previous: [CGWindowID: CGRect], to current: [CGWindowID: CGRect],
                           banks: [Bank], in scene: Snow) {
    for parked in storedBalls {
      parked.updateWindowSupport(from: previous, to: current, banks: banks, in: scene)
    }
    guard phase == .parked, !waitingForMail, let support = supportBank,
          support.id != 0, support.id != UInt32.max else { return }
    let id = support.id
    if let before = previous[id], let after = current[id],
       before.minX == after.minX && before.maxY == after.maxY,
       let sameRoof = banks.first(where: { $0.id == id && body.position.x >= $0.edge.minX
         && body.position.x <= $0.edge.maxX && $0.edge.minY == support.edge.minY }) {
      supportBank = sameRoof
      supportX = body.position.x - sameRoof.edge.minX
      return
    }
    dropPackedBall(from: id, in: scene)
  }

  @discardableResult
  func dropFromWindow(_ id: CGWindowID, in scene: Snow) -> Bool {
    var dropped = dropPackedBall(from: id, in: scene)
    for parked in storedBalls where parked.dropPackedBall(from: id, in: scene) { dropped = true }
    return dropped
  }

  @discardableResult
  private func dropPackedBall(from id: CGWindowID, in scene: Snow) -> Bool {
    guard phase == .parked, !waitingForMail, supportBank?.id == id else { return false }
    supportBank = nil
    droppedFromWindow = id
    startFlight(CGVector(dx: 0, dy: -55))
    scene.presentFallingSnow(duration: 0.4)
    return true
  }
  private weak var passengerOwner: WinterExtras?
  private weak var detachedTierOwner: WinterExtras?
  private var armed = false
  func pickup(_ p: CGPoint, at time: Double, in scene: Snow, grip: BallGrip) {
    guard phase == .ready else { return }
    if stacksPackedBalls, let tier = scene.extras.takeTopTier(at: p) {
      detachedTierOwner = scene.extras
      scooped = true
      radius = tier.radius
      gatheredSnowArea = tier.area
      holder = grip
      startPoint = tier.center
      start(p, center: tier.center, at: time)
      return
    }
    guard let base = scene.extras.lift(at: p, onto: body) else { return }
    passengerOwner = scene.extras
    body.texture = nil
    radius = base
    holder = grip
    startPoint = p
    start(p, center: p, at: time)
  }
  private var startPoint = CGPoint.zero
  private var removed = [(Bank, Int, CGFloat)]()
  func scoop(_ p: CGPoint, at time: Double, bank: Bank, grip: BallGrip? = nil) {
    guard phase == .ready else { return }
    scooped = true
    holder = grip
    radius = 10
    take(bank, from: p.x - 11, to: p.x + 11)
    let center = CGPoint(x: p.x, y: bank.edge.minY + radius)
    startPoint = center
    start(p, center: center, at: time)
  }
  private func take(_ bank: Bank, from lo: CGFloat, to hi: CGFloat) {
    var volume: CGFloat = 0
    for i in bank.index(lo)...bank.index(hi) where bank.heights[i] > 0.18 {
      let before = bank.heights[i]
      let capacity = (44 * 44 - radius * radius) / 1.35 - volume
      let amount = stacksPackedBalls ? min(before, max(0, capacity) / bank.step) : before
      guard amount > 0.001 else { break }
      removed.append((bank, i, before))
      bank.heights[i] -= amount
      volume += amount * bank.step
    }
    guard volume > 0 else { return }
    gatheredSnowArea += volume
    radius = min(44, sqrt(radius * radius + volume * 1.35))
    bank.dirty = true
    bank.redraw()
  }
  static let art: NSImage = {
    let image = NSImage(size: NSSize(width: 112, height: 112))
    image.lockFocus()
    defer { image.unlockFocus() }
    let disc = NSBezierPath()
    for i in 0..<90 {
      let a = Double(i) * Double.pi / 45
      let r = 51 + 0.7 * sin(a * 7) + 0.9 * cos(a * 5) + 0.4 * sin(a * 23)
      let p = CGPoint(x: 56 + r * cos(a), y: 56 + r * sin(a))
      if i == 0 { disc.move(to: p) } else { disc.line(to: p) }
    }
    disc.close()
    NSGradient(colors: [
      .white, NSColor(srgbRed: 0.93, green: 0.98, blue: 1, alpha: 1),
      NSColor(srgbRed: 0.71, green: 0.85, blue: 0.98, alpha: 1),
      NSColor(srgbRed: 0.42, green: 0.59, blue: 0.81, alpha: 1),
    ])!
    .draw(in: disc, relativeCenterPosition: NSPoint(x: -0.32, y: 0.48))
    NSGraphicsContext.saveGraphicsState()
    disc.addClip()
    for _ in 0..<850 {
      let a = CGFloat.random(in: 0...6.283)
      let r = sqrt(CGFloat.random(in: 0...1)) * 51
      let d = CGFloat.random(in: 0.6...3.2)
      (Bool.random()
        ? NSColor.white.withAlphaComponent(0.64)
        : NSColor(srgbRed: 0.23, green: 0.42, blue: 0.67, alpha: 0.12)).setFill()
      NSBezierPath(
        ovalIn: CGRect(x: 56 + r * cos(a) - d / 2, y: 56 + r * sin(a) - d / 2, width: d, height: d)
      ).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    return image
  }()
  private static let texture = SKTexture(image: art)

  init() {
    body = SKSpriteNode(texture: Self.texture)
    body.zPosition = 12
    body.isHidden = true
  }
  func attach(_ scene: Snow) {
    scene.addChild(body)
  }
  func reset() {
    armed = false
    detachedTierOwner?.finishTopTier(restore: true)
    detachedTierOwner = nil
    if passengerOwner != nil {
      passengerOwner?.restorePassenger()
      passengerOwner = nil
      body.childNode(withName: "passenger")?.removeFromParent()
      body.texture = Self.texture
    }
    if phase == .held { restoreGatheredSnow() }
    stopMailGesture()
    removed.removeAll()
    scooped = false
    gatheredSnowArea = 0
    liftedPacked = false
    supportBank = nil
    droppedFromWindow = nil
    waitingForMail = false
    phase = .ready
    holder?.window?.resignKey()
    holder = nil
    body.isHidden = true
    body.alpha = 1
    body.zRotation = 0
    body.xScale = 1
    body.yScale = 1
    compressionLeft = 0
    body.position = home
    velocity = .zero
    radius = 19
    spin = 0
    grip?.needsDisplay = true
    grip?.window?.ignoresMouseEvents = !visible
    grip?.window?.resignKey()
    grip?.scene?.updatePresentationRate()
  }
  func begin(_ p: CGPoint, at time: Double) {
    guard visible && phase == .ready else { return }
    holder = grip
    startPoint = home
    start(p, center: home, at: time)
  }
  private func start(_ p: CGPoint, center: CGPoint, at time: Double) {
    phase = .held
    heldSince = time
    heldDuration = 0
    offset = CGVector(dx: center.x - p.x, dy: center.y - p.y)
    body.position = center
    body.size = CGSize(width: radius * 2.18, height: radius * 2.18)
    body.isHidden = false
    flick = Flick()
    flick.record(p, at: time)
    grip?.needsDisplay = true
    grip?.scene?.view?.preferredFramesPerSecond = 60
  }
  func move(_ p: CGPoint, at time: Double, in scene: Snow) {
    guard phase == .held else { return }
    flick.record(p, at: time)
    let old = body.position
    var next = CGPoint(
      x: min(scene.size.width - radius, max(radius, p.x + offset.dx)),
      y: min(scene.size.height - radius, max(radius, p.y + offset.dy)))
    if passengerOwner != nil || liftedPacked {
      body.position = next
      if liftedPacked {
        heldDuration = max(heldDuration, time - heldSince)
        updateMailGesture(at: p, in: scene)
      }
      return
    }
    let dx = next.x - old.x
    let distance = hypot(dx, next.y - old.y)
    // Keep an extra rolling lane at the launcher height, above the Dock.
    var rolling = !scooped && abs(next.y - home.y) < 32
    if abs(next.y - old.y) < 35, abs(dx) > 0.1,
      let bank = scene.banks.first(where: { b in
        next.x >= b.edge.minX && next.x <= b.edge.maxX
          && (abs(p.y - b.edge.minY) < 16 || abs(next.y - radius - b.edge.minY) < 16)
      })
    {
      take(bank, from: min(old.x, next.x) - 5, to: max(old.x, next.x) + 5)
      next.y = bank.edge.minY + radius + 1
      offset.dy = next.y - p.y
      rolling = true
    } else if rolling && abs(next.y - old.y) < 35 {
      radius = min(44, radius + abs(dx) * 0.065)
    }
    body.position = next
    body.size = CGSize(width: radius * 2.18, height: radius * 2.18)
    if !scene.reduced { body.zRotation -= dx / radius * (rolling ? 0.82 : 0.22) }
    if !scene.reduced && distance > 14 && scene.flakes.count < 1050 {
      scene.spawn(CGPoint(x: next.x, y: next.y - radius * 0.8), velocity: -dx * 1.5)
    }
  }
  func release(_ p: CGPoint, at time: Double, in scene: Snow) {
    guard phase == .held else { return }
    move(p, at: time, in: scene)
    let v = flick.velocity
    if let owner = detachedTierOwner {
      detachedTierOwner = nil
      let tapped = hypot(body.position.x - startPoint.x, body.position.y - startPoint.y) < 6
        && hypot(v.dx, v.dy) < 100
      owner.finishTopTier(restore: tapped, addTier: tapped)
      if tapped {
        reset()
        return
      }
    }
    if let owner = passengerOwner {
      let distance = hypot(p.x - startPoint.x, p.y - startPoint.y)
      guard distance > 30 && hypot(v.dx, v.dy) > 400 else {
        owner.restorePassenger(addTier: distance < 6)
        reset()
        return
      }
    }
    if !scooped && !liftedPacked
      && hypot(body.position.x - startPoint.x, body.position.y - startPoint.y) < 5
      && hypot(v.dx, v.dy) < 100
    {
      reset()
      return
    }
    let smallGesture =
      scooped && hypot(body.position.x - startPoint.x, body.position.y - startPoint.y) < 8
    if activeMailGesture?(self, .release(at: p, velocity: v)) == true {
      waitingForMail = true
      park(at: startPoint, in: scene)
      return
    }
    let handlingPackedSnow = scooped || liftedPacked
    // Speed along a roof packs snow. A flick only becomes a throw after
    // lifting the ball clear of the surface.
    let onSnow = stacksPackedBalls && handlingPackedSnow
      && restingBank(under: body.position, in: scene).map { roof in
        let height = roof.edge.minY + roof.surface(body.position.x - roof.edge.minX)
        let clearance = body.position.y - radius - height
        return clearance >= -15 && clearance <= 12
      } == true
    let placing = hypot(v.dx, v.dy) < 235 || onSnow
    let lowering = liftedPacked && v.dy < 0 && v.dy > -650 && abs(v.dx) < 235
    if stacksPackedBalls && handlingPackedSnow, gatheredSnowArea > 0, placing || lowering {
      let tap = liftedPacked && heldDuration < 0.25
        && hypot(body.position.x - startPoint.x, body.position.y - startPoint.y) < 5
      if (liftedPacked && joinParkedBall(in: scene))
        || scene.extras.stackPackedBall(at: body.position, radius: radius, snowArea: gatheredSnowArea,
                                       canStart: tap, allowSideContact: placing, in: scene) {
        removed.removeAll()
        reset()
        return
      }
    }
    if (scooped && smallGesture) || (handlingPackedSnow && placing) {
      park(at: body.position, in: scene)
      return
    }
    if hypot(v.dx, v.dy) < 235,
      let bank = scene.banks.filter({ b in
        let delta = body.position.y - radius - b.edge.minY
        return body.position.x >= b.edge.minX && body.position.x <= b.edge.maxX && delta >= -20
          && delta < 110
      }).max(by: { $0.edge.minY < $1.edge.minY })
    {
      scene.extras.place(at: body.position, radius: radius, on: bank, in: scene)
      removed.removeAll()
      reset()
      return
    }
    scene.extras.arm(at: body.position, radius: radius)
    launch(v)
  }
  func launch(_ v: CGVector) {
    guard phase == .held else { return }
    droppedFromWindow = nil
    startFlight(v)
  }

  private func startFlight(_ v: CGVector) {
    stopMailGesture()
    velocity = v
    let rolledThrow = stacksPackedBalls && (scooped || liftedPacked)
    let speed = hypot(v.dx, v.dy)
    armed = rolledThrow ? speed >= 235 : speed > 400
    spin = -v.dx / radius * (passengerOwner == nil ? 0.24 : 0.045)
    phase = .flying
    removed.removeAll()
    holder?.window?.resignKey()
    holder = nil
    grip?.window?.ignoresMouseEvents = true
    grip?.window?.resignKey()
  }

  func step(_ delta: Double, in scene: Snow) {
    if phase == .held && liftedPacked {
      heldDuration += delta
      if activeMailGesture == nil, let p = flick.samples.last?.1 {
        updateMailGesture(at: p, in: scene)
      }
      return
    }
    if phase == .parked {
      seatPacked(in: scene, dt: delta)
      return
    }
    if phase == .settling {
      if compressionLeft > 0 {
        compressionLeft = max(0, compressionLeft - delta)
        squashAtContact()
      }
      cooldown -= delta
      if cooldown <= 0 { reset() }
      return
    }
    guard phase == .flying else { return }
    var remaining = delta
    while remaining > 0 && phase == .flying {
      let dt = min(remaining, 1.0 / 180)
      remaining -= dt
      let old = body.position
      // Integrate linear drag exactly. Frame boundaries may split a physics step.
      let k = 0.26 * 19 / radius
      let travel = -expm1(-dt * k) / k
      let dx = velocity.dx * travel
      let dy = velocity.dy * travel - (1850 / k) * (dt - travel)
      velocity.dx -= k * dx
      velocity.dy -= k * dy + 1850 * dt
      if !scene.reduced { body.zRotation += spin * dt }

      // Find the first crossing of a screen edge or a piecewise-linear drift.
      // A quick flick can cross multiple height samples in a single substep.
      var t: CGFloat = 2
      var surface: Bank?
      if dx < 0 { t = min(t, (radius - old.x) / dx) }
      if dx > 0 { t = min(t, (scene.size.width - radius - old.x) / dx) }
      if dy > 0 { t = min(t, (scene.size.height - radius - old.y) / dy) }
      if dy < 0 {
        t = min(t, (radius - old.y) / dy)
        for bank in scene.banks where bank.id != droppedFromWindow {
          let y = old.y - radius - bank.edge.minY
          guard y >= 0, bank.id == 0 || y + dy <= 15 else { continue }
          let x = old.x - bank.edge.minX
          var start: CGFloat = 0, end: CGFloat = 1
          if dx != 0 {
            let lhs = -x / dx, rhs = (bank.edge.width - x) / dx
            start = max(start, min(lhs, rhs))
            end = min(end, max(lhs, rhs))
          } else if x < 0 || x > bank.edge.width { continue }
          guard start <= end, start < t else { continue }
          func gap(_ u: CGFloat) -> CGFloat {
            let sample = max(0, (x + dx * u) / bank.step)
            let i = min(Int(sample), bank.heights.count - 2)
            let h = bank.heights[i] + (bank.heights[i + 1] - bank.heights[i]) * (sample - CGFloat(i))
            return y + dy * u - h
          }
          var above = gap(start)
          // Windows only catch snow arriving from above.
          guard above >= -0.01 else { continue }
          var knot = dx > 0 ? floor((x + dx * start) / bank.step) + 1
            : ceil((x + dx * start) / bank.step) - 1
          while start < end && start < t {
            let stop = dx == 0 ? end : min(end, (knot * bank.step - x) / dx)
            knot += dx > 0 ? 1 : -1
            if stop <= start { continue }
            let below = gap(stop)
            if below <= 0 {
              let hit = above <= 0 ? start : start + (stop - start) * above / (above - below)
              if hit <= t { t = hit; surface = bank }
              break
            }
            above = below
            start = stop
          }
        }
      }
      let fraction = min(1, max(0, t))
      let p = CGPoint(x: old.x + dx * fraction, y: old.y + dy * fraction)
      // Resolve the first figure along the path that was not blocked by a
      // window or screen edge. A close-range throw gets the same contact test.
      if armed, let hit = scene.extras.hit(from: old, to: p, radius: radius, in: scene, velocity: velocity) {
        body.position = hit
        let speed = max(1, hypot(velocity.dx, velocity.dy))
        impact(hit, normal: CGVector(dx: -velocity.dx / speed, dy: -velocity.dy / speed),
               on: nil, in: scene)
        return
      }
      body.position = p
      if t <= 1 {
        let normal: CGVector
        if surface != nil { normal = CGVector(dx: 0, dy: 1) }
        else if dx < 0 && p.x <= radius + 0.01 { normal = CGVector(dx: 1, dy: 0) }
        else if dx > 0 && p.x >= scene.size.width - radius - 0.01 { normal = CGVector(dx: -1, dy: 0) }
        else { normal = CGVector(dx: 0, dy: dy < 0 ? 1 : -1) }
        let contact = CGPoint(x: p.x - normal.dx * radius, y: p.y - normal.dy * radius)
        let landing = surface ?? (normal.dy == 1 ? scene.banks.first { $0.id == 0 } : nil)
        impact(contact, normal: normal, on: landing, in: scene)
        step(remaining + dt * (1 - fraction), in: scene)
        return
      }
    }
  }
  private func squashAtContact() {
    let remaining = compressionLeft / Self.compressionDuration
    body.yScale = 0.14 + 0.56 * remaining
    body.xScale = 1.06 + 0.18 * (1 - remaining)
    body.position = CGPoint(x: compressionPoint.x, y: compressionPoint.y + radius * body.yScale)
    body.alpha = min(1, remaining * 1.85)
    body.isHidden = compressionLeft == 0
    if body.isHidden { body.alpha = 1 }
  }

  private func impact(_ point: CGPoint, normal: CGVector, on bank: Bank?, in scene: Snow) {
    phase = .settling
    cooldown = 0.32
    body.isHidden = true
    let speedIntoSurface = max(0, -(velocity.dx * normal.dx + velocity.dy * normal.dy))
    let strength = min(1, speedIntoSurface / 1050)
    let tangent = CGVector(dx: normal.dy, dy: -normal.dx)
    let alongSurface = velocity.dx * tangent.dx + velocity.dy * tangent.dy
    let carry = min(105, max(-105, alongSurface * 0.19))
    if !scene.reduced {
      scene.presentFallingSnow(duration: 0.22)
      if bank != nil && passengerOwner == nil {
        compressionPoint = point
        compressionLeft = Self.compressionDuration
        body.zRotation = 0
        squashAtContact()
      }
    }

    var snow = 0.46 * radius * radius
    let chunks = min(scene.remainingGrainBudget, 2 + Int(strength * 3))
    let dust = min(scene.remainingGrainBudget - chunks, 4 + Int(strength * 5))
    if !scene.reduced {
      // The heavy chunks skim the surface, and the lighter powder lifts a
      // little farther. Most of the snow remains where the ball hit.
      for i in 0..<(chunks + dust) {
        let chunk = i < chunks
        let side: CGFloat = i.isMultiple(of: 2) ? 1 : -1
        let offset = side * radius * .random(in: 0.02...0.30)
        let clearance: CGFloat = chunk ? .random(in: 2...4) : .random(in: 3...7)
        let start = CGPoint(x: point.x + tangent.dx * offset + normal.dx * clearance,
                            y: point.y + tangent.dy * offset + normal.dy * clearance)
        let portion: CGFloat = chunk ? .random(in: 0.10...0.20) : .random(in: 0.012...0.032)
        let area = snow * portion * (0.62 + strength * 0.38)
        guard let particle = scene.spawnGrain(at: start, area: area, source: bank?.id ?? 0,
                                             canLandOnSource: true) else { break }
        snow -= area
        let spread = chunk ? CGFloat.random(in: 42...94) : .random(in: 14...69)
        let lift = chunk ? CGFloat.random(in: 18...42) : .random(in: 37...82)
        let across = carry + side * spread * (0.42 + strength * 0.78)
        let away = lift * (0.44 + strength * 0.76)
        particle.vx = tangent.dx * across + normal.dx * away
        particle.vy = tangent.dy * across + normal.dy * away
        if !chunk {
          particle.size = CGSize(width: particle.size.width * 0.7, height: particle.size.height * 0.7)
          particle.alpha *= 0.68
        }
      }
    }
    if let bank {
      let center = point.x - bank.edge.minX + carry * 0.045
      let spread = radius * (0.62 + 0.32 * strength)
      for (offset, weight) in [(-1.0, 0.09), (-0.5, 0.22), (0, 0.38), (0.5, 0.22), (1, 0.09)] {
        bank.deposit(snow * weight, at: center + spread * offset)
      }
      bank.redraw()
    }
  }
}
