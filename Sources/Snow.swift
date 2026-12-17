import Cocoa
import SpriteKit

// All coordinates are in screen-local points with the origin at bottom left.
func ledges(_ windows: [CGRect], in bounds: CGRect, includeUpperEdge: Bool = false) -> [(Int, CGRect)] {
  var result = [(Int, CGRect)]()
  let upperLimit = includeUpperEdge ? bounds.maxY : bounds.height - 12
  for (i, w) in windows.enumerated() where w.maxY > 24 && w.maxY < upperLimit {
    let edge = CGRect(x: w.minX + 12, y: w.maxY, width: w.width - 24, height: 1)
    var spans = [edge]
    for front in windows.prefix(i) where front.intersects(edge.insetBy(dx: 0, dy: -9)) {
      spans = spans.flatMap { s -> [CGRect] in
        if s.maxX <= front.minX || s.minX >= front.maxX { return [s] }
        var pieces = [CGRect]()
        if s.minX < front.minX {
          pieces.append(CGRect(x: s.minX, y: s.minY, width: front.minX - s.minX, height: 1))
        }
        if s.maxX > front.maxX {
          pieces.append(CGRect(x: front.maxX, y: s.minY, width: s.maxX - front.maxX, height: 1))
        }
        return pieces
      }
    }
    for span in spans where span.width >= 32 {
      let clipped = span.intersection(bounds)
      if !clipped.isNull && clipped.width > 0 { result.append((i, clipped)) }
    }
  }
  return result
}

final class Bank {
  var edge: CGRect
  let id: CGWindowID
  let node = SKShapeNode()
  var heights: [CGFloat]
  let peaks: [CGFloat]
  private let shadowRatios: [CGFloat]
  let under = SKShapeNode()
  let shade = SKShapeNode()
  let step: CGFloat
  let friction: [CGFloat]
  var flowing: [Bool]
  var spill: CGFloat = 0
  var nextTiltClumpArea: CGFloat = 0
  var tiltRollTime: Double = 0
  var nextTiltBreak: Double = 0.27
  var tiltMobility: [CGFloat]
  var slideDirection = 0
  var dirty = true
  var nextImpact = 0.0
  private var topClip: CGFloat?

  func clipRidge(to space: CGFloat?) {
    let limit = space.flatMap { $0 < 16 ? max(0, $0) : nil }
    guard limit != topClip else { return }
    topClip = limit
    dirty = true
    let fade = min(1, (limit ?? 2) / 2)
    node.alpha = fade * fade * (3 - 2 * fade)
  }
  var continuesLeft = false {
    didSet { if continuesLeft != oldValue { dirty = true } }
  }
  var continuesRight = false {
    didSet { if continuesRight != oldValue { dirty = true } }
  }
  var roundsRidgeEnds = false {
    didSet { if roundsRidgeEnds != oldValue { dirty = true } }
  }
  // Only the floor can carry Maple. Keep the actual snow samples intact so
  // cancelling a scoop restores the original amount, even under her paws.
  var pawPrint: ClosedRange<Int>? {
    didSet { if pawPrint != oldValue { dirty = true } }
  }
  private(set) var support: CGFloat = 0

  func surfaceHeight(_ index: Int) -> CGFloat {
    pawPrint?.contains(index) == true ? support : heights[index]
  }

  init(_ edge: CGRect, id: CGWindowID = 0) {
    self.id = id
    self.edge = edge
    let n = Int(ceil(edge.width / 6))
    step = edge.width / CGFloat(n)
    shadowRatios = (0...n).map { 0.39 + 0.12 * cos(CGFloat($0) * 0.43) }
    // Two scales of rounded wind deposits. Give each window its own stable profile.
    let phase = Double(id % 101) * 0.87
    let floor = edge.minY == 0
    var mounds = [CGFloat](repeating: 0, count: n + 1)
    var center = 1.0
    while center < Double(n) + 7 {
      let span = 3.7 + 2.3 * cos(phase + center * 3.48)
      let depth = 4.7 + 3.1 * sin(phase + center * 1.12)
      let low = max(0, Int(center - span * 3))
      let high = min(n, Int(center + span * 3))
      if low <= high {
        for j in low...high {
          let t = (Double(j) - center) / span
          mounds[j] += depth * exp(-t * t * 0.68)
        }
      }
      center += 8.6 + 3.35 * sin(phase + center * 0.89)
    }
    peaks = mounds.enumerated().map { j, h in
      let x = Double(j)
      let cap = 4.5 + h * 0.98 + 1.2 * sin(phase + x * 0.47) + 0.68 * cos(phase + x * 1.14)
      return min(15, max(3.2, cap + (floor ? 1.2 : 0)))
    }
    heights = peaks.map { $0 * 0.66 }
    flowing = [Bool](repeating: false, count: n + 1)
    tiltMobility = [CGFloat](repeating: 0, count: n + 1)
    friction = (0...n).map { j in
      let x = CGFloat(j)
      return 0.45 + 0.23 * cos(x * 0.54 + phase) + 0.085 * sin(x * 1.31 - phase)
    }
    for layer in [node, under, shade] {
      layer.isAntialiased = true
      layer.lineWidth = 0
    }
    node.fillColor = NSColor(srgbRed: 0.97, green: 0.987, blue: 1, alpha: 0.98)
    under.strokeColor = .clear
    under.fillColor = NSColor(srgbRed: 0.1, green: 0.26, blue: 0.44, alpha: 0.21)
    under.position.y = -0.75
    under.zPosition = -0.5
    node.addChild(under)
    shade.strokeColor = .clear
    shade.fillColor = NSColor(srgbRed: 0.67, green: 0.83, blue: 0.97, alpha: 0.31)
    shade.zPosition = 0.1
    node.addChild(shade)
    node.strokeColor = .clear
    node.position = edge.origin
    redraw()
  }

  func index(_ x: CGFloat) -> Int {
    min(heights.count - 1, max(0, Int(((x - edge.minX) / step).rounded())))
  }

  func land(_ i: Int) {
    for j in max(0, i - 2)...min(i + 2, heights.count - 1) {
      let cap = peaks[j]
      let growth = (1 - heights[j] / cap) * CGFloat(3 - abs(i - j)) * 0.42
      // Avoid tessellating three entire paths for subpixel changes on a full bank.
      guard growth > 0 else { continue }
      heights[j] = growth < 0.01 ? cap : heights[j] + growth
      dirty = true
    }
  }

  func redraw() {
    guard dirty else { return }
    dirty = false
    // A soft, level seat, not a rigid bridge between two high snow peaks.
    // Both feet follow the exact path drawn this frame.
    if let pawPrint {
      support = heights[pawPrint].reduce(0, +) / CGFloat(pawPrint.count)
    } else {
      support = 0
    }
    let path = ridge(shaded: false)
    node.path = path
    under.path = path
    shade.path = ridge(shaded: true)
  }

  private func ridge(shaded: Bool) -> CGPath {
    let path = CGMutablePath()
    path.move(to: .zero)
    let taper = min(22, edge.width * 0.28)
    func crest(_ i: Int) -> CGFloat {
      var height = surfaceHeight(i) * (shaded ? shadowRatios[i] : 1)
      if roundsRidgeEnds && taper > 0 {
        let x = CGFloat(i) * step
        let left = continuesLeft ? taper : x
        let right = continuesRight ? taper : edge.width - x
        let t = min(1, max(0, min(left, right) / taper))
        height *= t * t * (3 - 2 * t)
      }
      return min(topClip ?? .infinity, height)
    }
    var previous = crest(0)
    if continuesLeft { path.addLine(to: CGPoint(x: 0, y: previous)) }
    for i in 1..<heights.count {
      let x = CGFloat(i) * step
      let y = crest(i)
      path.addQuadCurve(
        to: CGPoint(x: x - step / 2, y: (y + previous) / 2),
        control: CGPoint(x: x - step, y: previous))
      previous = y
    }
    path.addQuadCurve(to: CGPoint(x: edge.width, y: continuesRight ? previous : 0),
                      control: CGPoint(x: edge.width, y: previous))
    if continuesRight { path.addLine(to: CGPoint(x: edge.width, y: 0)) }
    path.closeSubpath()
    return path
  }
}

final class Flake: SKSpriteNode {
  var grainArea: CGFloat = 0
  var depth: CGFloat = 0
  var phase: CGFloat = 0
  var vx: CGFloat = 0
  var vy: CGFloat = 0
  var spray = false
  // Keep the simulated position without touching SpriteKit while occluded.
  var coveredPoint: CGPoint?
  var source: CGWindowID?
  var canLandOnSource = false
  var isWindowFall = false
  weak var spillBank: Bank?
  var age: Double = 0
  var generation = 0
  var spin: CGFloat = 0
  var behind = false
}

final class Snow: SKScene {
  // All sprites have explicit depth and there are no masks or 3D nodes.
  static func configure(_ view: SKView) {
    view.disableDepthStencilBuffer = true
    view.ignoresSiblingOrder = true
  }

  // Reserve enough time for the foreground app when several frames run late.
  private var lateFrames = 0
  private var easeUntil = 0.0
  var quiet: Bool { lightOverlay || last < easeUntil }
  private var spareFlakes = [Flake]()
  private var fallingCount = 0
  private var airborneGrains = 0
  private var grainsThisFrame = 0
  var remainingGrainBudget: Int {
    max(0, min((quiet ? 14 : 28) - grainsThisFrame, (quiet ? 48 : 96) - airborneGrains))
  }
  let ball = Snowball()
  let extras = WinterExtras()
  let gravity = Gravity()
  var sensors: MotionSensors?
  var weather: SnowWeather?
  var inverted = false
  var directScoop = true
  var scoopPanel: GripPanel?
  var onDesktopSnow: ((Snowball, DesktopSnowGesture) -> Bool)?
  var popupRects = [CGRect]()
  var fullscreen = false
  var lastFull = false
  var frameLimit = 30
  private var tracksWindowMotion = false
  private var fallPresentationUntil = 0.0
  private var lastGrainBudgetReset = 0.0
  private var lastSimulation = 0.0
  var windowFrameOverrides: (() -> [CGWindowID: CGRect])?
  var windowPresentationTrace: ((Snow) -> Void)?
  var windowTrackingFPS = 60
  var previousFrameOverrides = [CGWindowID: CGRect]()
  var dismissedWindowIDs = Set<CGWindowID>()
  var pendingWindowFalls = [WindowFall]()
  var windowOverridesObservedAt = 0.0
  var nextPowerCheck: Double = 0
  var energySaving = false
  func clearSnow() {
    ball.reset()
    ball.clearStoredBalls()
    extras.clear()
    for flake in flakes { flake.removeFromParent() }
    flakes.removeAll()
    fallingCount = 0
    airborneGrains = 0
    grainsThisFrame = 0
    gravity.cancelCapFall()
    recentBankSlices.removeAll()
    pendingWindowFalls.removeAll()
    windowDust.removeAll()
    nextWindowShake.removeAll()
    for b in banks {
      b.stopSlide()
      b.heights = b.heights.map { _ in 0 }
      b.dirty = true
      b.redraw()
    }
  }
  var banks = [Bank]() {
    didSet {
      if oldValue.first !== banks.first, maple != nil {
        oldValue.first?.pawPrint = nil
        seatMaple()
      }
    }
  }
  weak var maple: PetSprite? {
    didSet { seatMaple() }
  }
  private var landingSpeed: CGFloat = 0

  private func seatMaple() {
    if let floor = banks.first, floor.id == 0 && floor.edge.minY == 0 {
      updateMapleFootprint(on: floor)
      floor.redraw()
    }
    settleMaple(dt: 0, immediate: true)
  }

  private func updateMapleFootprint(on floor: Bank) {
    floor.pawPrint = maple.flatMap { pet in
      guard !pet.held else { return nil }
      let x = pet.position.x
      let facingLeft = pet.xScale < 0
      return floor.index(x - (facingLeft ? 24 : 30))...floor.index(x + (facingLeft ? 30 : 24))
    }
  }

  func pauseMapleWander() { maple?.pauseWander() }

  func pickUpMaple() -> CGPoint? {
    guard let maple, !maple.isHidden else { return nil }
    maple.pickUp()
    landingSpeed = 0
    if let floor = banks.first, floor.id == 0 && floor.edge.minY == 0 {
      updateMapleFootprint(on: floor)
      floor.redraw()
    }
    updatePresentationRate()
    return CGPoint(x: origin.x + maple.position.x, y: origin.y + maple.position.y)
  }

  func carryMaple(to point: CGPoint) {
    maple?.carry(to: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
  }

  func putDownMaple() {
    guard let maple, maple.held else { return }
    maple.putDown()
    if let floor = banks.first, floor.id == 0 && floor.edge.minY == 0 {
      updateMapleFootprint(on: floor)
      floor.redraw()
    }
    settleMaple(dt: 0, immediate: view?.window?.isVisible != true)
    updatePresentationRate()
  }

  private func settleMaple(dt: CGFloat, immediate: Bool = false) {
    guard let maple, !maple.held else { return }
    // The soft edge of the fur starts 1.5 pt above the texture baseline.
    // SpriteKit stores positions as Float, so quantize once to avoid touching
    // the scene graph every frame for a sub-pixel rounding difference.
    let target = CGFloat(Float((banks.first?.support ?? 0) - 1.5))
    let y = maple.position.y
    if immediate || reduced || y <= target {
      landingSpeed = 0
      if y != target { maple.position.y = target }
    } else {
      let drop = landingSpeed * dt + 520 * dt * dt
      landingSpeed += 1040 * dt
      maple.position.y = max(target, y - drop)
    }
  }
  var flakes = [Flake]()
  var density = 1
  var intensityPercent: Int? = nil

  // Preserve the original three presets while interpolating in points, not pixels.
  static func flakeRate(percent: Int) -> Double {
    let p = Double(max(0, min(100, percent)))
    if p <= 20 { return 48 * p / 20 }
    if p <= 50 { return 48 + 64 * (p - 20) / 30 }
    return 112 + 118 * (p - 50) / 50
  }
  var piles = true
  var origin = CGPoint.zero
  var screenGeometry: SnowScreenGeometry?
  var smoothTopEdge = false
  var smoothWindowCaps = false
  var last: Double = 0
  var previous: CGPoint?
  var seenSnapshot = 0
  var seenGeometry = -1
  var scannedPiles = false
  var draggingSince = 0.0
  var wasPressed = false
  var lightOverlay = false
  var nextScan: Double = 0
  var nextDraw: Double = 0
  var gust: CGFloat = 0
  var reduced = false

  lazy var dot: SKTexture = {
    let image = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
      NSGradient(colors: [.white, .white, NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
      return true
    }
    return SKTexture(image: image)
  }()

  private static let grainTextures: [SKTexture] = (0..<4).map { variant in
    let image = NSImage(size: NSSize(width: 48, height: 48), flipped: false) { rect in
      let center = CGPoint(x: rect.midX, y: rect.midY)
      let phase = Double(variant) * 1.91
      let points: [CGPoint] = (0..<9).map { index in
        let angle = Double(index) * 2 * .pi / 9
        let radius = 17 + 3.8 * cos(angle * 3 + phase) + 1.8 * sin(angle * 5 + phase)
        return CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
      }
      let mask = CGMutablePath()
      func midpoint(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
      }
      mask.move(to: midpoint(points[8], points[0]))
      for i in points.indices {
        mask.addQuadCurve(to: midpoint(points[i], points[(i + 1) % points.count]),
                          control: points[i])
      }
      mask.closeSubpath()
      guard let context = NSGraphicsContext.current?.cgContext else { return false }
      context.saveGState()
      defer { context.restoreGState() }
      context.addPath(mask)
      context.clip()
      NSGradient(starting: NSColor(srgbRed: 0.64, green: 0.79, blue: 0.96, alpha: 0.92),
                 ending: .white)?.draw(in: rect, angle: 68)
      return true
    }
    let texture = SKTexture(image: image)
    texture.filteringMode = .linear
    return texture
  }

  func spawn(_ point: CGPoint? = nil, velocity: CGFloat = 0) {
    let f: Flake
    if let recycled = spareFlakes.popLast() {
      f = recycled
      f.texture = dot
      f.spin = 0
      f.vx = 0
      f.vy = 0
      f.source = nil
      f.isWindowFall = false
      f.spillBank = nil
      f.grainArea = 0
      f.generation = 0
      f.age = 0
      f.behind = false
      f.spray = false
      f.coveredPoint = nil
      f.isHidden = false
      f.zRotation = 0
    } else {
      f = Flake(texture: dot)
      f.zPosition = 0.25
    }
    f.depth = CGFloat.random(in: 0...1)
    f.phase = CGFloat.random(in: 0...6.28)
    let d = 2.2 + 5.8 * f.depth * f.depth
    f.size = CGSize(width: d, height: d)
    f.alpha = 0.32 + 0.63 * f.depth
    f.position = point ?? CGPoint(x: CGFloat.random(in: 0...size.width), y: size.height + 5)
    if point != nil {
      f.spray = true
      f.vx = velocity + CGFloat.random(in: -65...65)
      f.vy = CGFloat.random(in: 45...130)
    } else {
      fallingCount += 1
    }
    addChild(f)
    flakes.append(f)
  }

  func spawnGrain(at point: CGPoint, area: CGFloat, source: CGWindowID,
                  canLandOnSource: Bool = false) -> Flake? {
    guard remainingGrainBudget > 0 else { return nil }
    spawn(point)
    let flake = flakes.last!
    flake.source = source
    flake.canLandOnSource = canLandOnSource
    flake.grainArea = area
    flake.texture = Self.grainTextures.randomElement()
    let side = min(7, sqrt(area))
    flake.size = CGSize(width: side * .random(in: 1.28...1.82),
                        height: side * .random(in: 0.92...1.38))
    flake.zRotation = .random(in: -.pi ... .pi)
    flake.spin = .random(in: -6...6)
    flake.alpha = .random(in: 0.78...1)
    airborneGrains += 1
    grainsThisFrame += 1
    return flake
  }

  @discardableResult
  func spawnCapBreak(at point: CGPoint, area: CGFloat, source: CGWindowID,
                     vx: CGFloat, vy: CGFloat, behind: Bool = false, rolling: Bool = false) -> Bool {
    let split = area >= 115 && remainingGrainBudget >= 2 && Bool.random()
    let small = split ? area * .random(in: 0.18...0.32) : 0
    guard let main = spawnGrain(at: point, area: area - small, source: source) else { return false }
    func shape(_ clump: Flake, push: CGFloat, fall: CGFloat) {
      let aspect = CGFloat.random(in: 1.35...2.65)
      clump.size = CGSize(width: 1.3 * sqrt(clump.grainArea * aspect),
                          height: 1.3 * sqrt(clump.grainArea / aspect))
      clump.vx = push
      clump.vy = fall
      clump.behind = behind
      if rolling {
        clump.spin = -push / max(4, clump.size.width * 0.55)
      }
    }
    shape(main, push: vx, fall: vy)
    if split, let chip = spawnGrain(at: CGPoint(x: point.x, y: point.y + .random(in: 2...6)),
                                   area: small, source: source) {
      shape(chip, push: vx * .random(in: 0.45...1.38), fall: vy * .random(in: 0.48...0.86))
    }
    return true
  }

  func shed(
    _ bank: Bank, fraction: CGFloat, velocity: CGVector, offset: CGVector, around hit: Int? = nil,
    generation: Int = 0, fallingSpeed: CGFloat? = nil, depthLimit: CGFloat = 3.2,
    maxGrains: Int = .max, spread: Bool = false
  ) {
    let limit = min(remainingGrainBudget, maxGrains)
    guard limit > 0 else { return }
    // Break the upper layer into neighboring patches, leaving the frozen peaks.
    let range = hit.map { max(0, $0 - 2)...min(bank.heights.count - 1, $0 + 2) }
      ?? 0...(bank.heights.count - 1)
    let start = Int.random(in: range)
    var phase = CGFloat.random(in: 0..<1)
    var loose = false
    var emitted = 0
    let spacing = spread ? max(1, range.count / limit) : 1
    for (sample, step) in stride(from: 0, to: range.count, by: spacing).enumerated() {
      if sample.isMultiple(of: 4) {
        phase += fraction
        loose = phase >= 1
        if loose { phase -= 1 }
      }
      guard loose else { continue }
      let strideOffset = Int.random(in: 0..<min(spacing, range.count - step))
      let i = range.lowerBound + (start - range.lowerBound + step + strideOffset) % range.count
      let depth = bank.heights[i]
      let core = 0.60 + 0.22 * bank.peaks[i]
      let amount = min(max(0, depth - core), depthLimit)
      guard amount > 0.25, bank.pawPrint?.contains(i) != true else { continue }
      let sampleX = CGFloat(i) * bank.step
      let x = min(bank.edge.width, max(0, sampleX + .random(in: -0.44...0.44) * bank.step))
      let y = max(0, depth - .random(in: 0...min(2.6, amount)))
      let point = CGPoint(x: bank.edge.minX + x + offset.dx, y: bank.edge.minY + y + offset.dy)
      if view != nil && (point.x < 0 || point.x > size.width) { continue }
      guard let grain = spawnGrain(at: point, area: amount * bank.step, source: bank.id)
      else { break }
      bank.heights[i] -= amount
      bank.dirty = true
      grain.generation = generation
      grain.vx = min(375, max(-375, velocity.dx * 0.48)) + .random(in: -28...28)
      grain.vy = min(90, max(-160, velocity.dy * 0.35)) + .random(in: -25...38)
      if let fallingSpeed { grain.vy = min(grain.vy, -fallingSpeed * .random(in: 0.66...1.46)) }
      emitted += 1
      if emitted == limit { break }
    }
  }

  var frames = [CGWindowID: CGRect]()
  var seamSupportedRoofs = [CGWindowID: Bool]()
  var seamProbeStart = 0
  var onScreenWindowIDs = Set<CGWindowID>()
  var velocities = [CGWindowID: CGVector]()
  var lastWindowMovement = [CGWindowID: Double]()
  var nextWindowShake = [CGWindowID: Double]()
  var windowDust = [CGWindowID: (distance: CGFloat, nextRelease: Double)]()
  var recentBankSlices = [CGWindowID: BankSlices]()
  var neighboringBankSample: ((CGWindowID, CGFloat, Double) -> BankHeightSample?)?
  var lastScan = 0.0
  var fastUntil = 0.0

  func sweep(_ p: CGPoint, dx: CGFloat) {
    for b in banks where b.edge.insetBy(dx: -18, dy: -19).contains(p) {
      for i in b.index(p.x - 28)...b.index(p.x + 28) where b.heights[i] > 0.4 {
        if b.pawPrint?.contains(i) == true { continue }
        if flakes.count < 900 {
          spawn(
            CGPoint(x: b.edge.minX + CGFloat(i) * b.step, y: b.edge.minY + b.heights[i]),
            velocity: dx * 4)
        }
        b.heights[i] *= 0.12
        b.dirty = true
      }
    }
  }

  func trackWindowMotion(_ active: Bool) {
    guard tracksWindowMotion != active else { return }
    tracksWindowMotion = active
    updatePresentationRate()
  }

  func presentFallingSnow(duration: Double = 0.24) {
    fallPresentationUntil = max(fallPresentationUntil, ProcessInfo.processInfo.systemUptime + duration)
    updatePresentationRate()
  }

  var snapshotMotionUntil = 0.0
  private var movingWindowPresentation: Bool { tracksWindowMotion || snapshotMotionUntil > 0 }

  func noteWindowGeometryMoved(at time: Double) {
    guard view != nil else { return }
    let needsRefresh = snapshotMotionUntil == 0
    snapshotMotionUntil = time + 0.18
    if needsRefresh { updatePresentationRate() }
  }

  func updatePresentationRate() {
    let quickPresentation = fallPresentationUntil > 0 || ball.isDroppingFromWindow
    let interactive = ball.phase == .held || ball.phase == .flying || maple?.held == true
    let interactiveRate = quiet || energySaving ? 30 : 60
    let motionRate = movingWindowPresentation ? windowTrackingFPS : 0
    view?.preferredFramesPerSecond = fullscreen ? 3
      : max(motionRate, quickPresentation ? 60 : (interactive ? interactiveRate : frameLimit))
  }

  override func update(_ time: TimeInterval) {
    let elapsed = max(0, time - last)
    let simulationElapsed = max(0, time - lastSimulation)
    let simulationInterval = 1.0 / Double(quiet ? 15 : frameLimit)
    if snapshotMotionUntil > 0 && time >= snapshotMotionUntil {
      snapshotMotionUntil = 0
      updatePresentationRate()
    }
    if fallPresentationUntil > 0 && ProcessInfo.processInfo.systemUptime >= fallPresentationUntil {
      fallPresentationUntil = 0
      updatePresentationRate()
    }
    let fallPresentation = fallPresentationUntil > 0
    let fastPresentationOnly = movingWindowPresentation || ball.isDroppingFromWindow
    let simulate = fallPresentation || !fastPresentationOnly || simulationElapsed >= simulationInterval - 0.002
    if simulate && (!fallPresentation || time - lastGrainBudgetReset >= simulationInterval - 0.002) {
      grainsThisFrame = 0
      lastGrainBudgetReset = time
    }
    if last > 0 && !fullscreen && ball.phase != .held && ball.phase != .flying && elapsed > 1.6 / Double(frameLimit) {
      lateFrames += 1
      if lateFrames >= 3 {
        easeUntil = time + 5
        lateFrames = 0
      }
    } else {
      lateFrames = max(0, lateFrames - 1)
    }
    let initial = last == 0
    last = time
    let dragging = view != nil && NSEvent.pressedMouseButtons & 1 != 0
    if view != nil { updateWindows(at: time, dragging: dragging) }
    windowPresentationTrace?(self)
    if fullscreen != lastFull {
      lastFull = fullscreen
      if fullscreen {
        ball.reset()
        scoopPanel?.orderOut(nil)
        ball.grip?.window?.orderOut(nil)
      } else if ball.visible {
        ball.grip?.window?.orderFrontRegardless()
      }
      view?.window?.alphaValue = fullscreen ? 0 : 1
      updatePresentationRate()
    }
    if fullscreen {
      lastSimulation = time
      return
    }
    let droppingBall = ball.isDroppingFromWindow
    if droppingBall { ball.step(min(0.05, elapsed), in: self) }
    if !simulate { return }
    lastSimulation = time
    // At 12–15 Hz the old 50 ms clamp would slow down falling snow.
    let dt = min(max(0.05, 1.25 / Double(frameLimit)), simulationElapsed)
    if time > nextPowerCheck {
      nextPowerCheck = time + 10
      energySaving = batteryPower()
    }
    gravity.tick(
      scene: self, dt: dt, time: time, lean: (sensors?.tilt ?? 0) * (inverted ? -1 : 1),
      lid: sensors?.angle, bumps: sensors?.bumpSerial ?? 0)
    let saving = energySaving || quiet
    let sliding = time < gravity.movingUntil
    let ambient = quiet ? (dragging && !movingWindowPresentation && time >= fastUntil ? 12 : 15)
      : (energySaving ? 20 : 30)
    let limit = sliding ? (saving ? 30 : 60) : ambient
    if limit != frameLimit {
      frameLimit = limit
      if ball.phase == .ready || ball.phase == .parked { updatePresentationRate() }
    }
    extras.step(dt, in: self)
    releasePendingWindowFalls()
    if !droppingBall { ball.step(dt, in: self) }
    ball.stepStoredBalls(dt, in: self)
    let mouse = NSEvent.mouseLocation
    let p = CGPoint(x: mouse.x - origin.x, y: mouse.y - origin.y)
    if size.width >= 300 {
      maple?.considerWandering(within: 96...(size.width - 96), reduced: reduced)
    }
    maple?.trackPointer(p)
    let dx = min(42, max(-42, p.x - (previous?.x ?? p.x)))
    previous = p
    let onSnow = updateScoop(at: p, dragging: dragging)
    if !onSnow && !dragging && !reduced && abs(dx) > 12 { sweep(p, dx: dx) }
    let rate: Double
    if let intensityPercent, weather?.density == nil {
      rate = Self.flakeRate(percent: intensityPercent)
    } else {
      let mode = weather?.density ?? density
      rate = mode < 0 ? 0 : [48.0, 112, 230][min(mode, 2)]
    }
    let temperature = weather?.temperature ?? -3
    if temperature > 0 {
      gravity.melt += dt
      if gravity.melt > 1 {
        for b in banks {
          b.heights = b.heights.map { max(0, $0 - gravity.melt * 0.023) }
          b.dirty = true
        }
        gravity.melt = 0
      }
    }
    let area = Double(size.width * size.height) / 1_000_000
    let count = min(quiet ? 140 : 700, Int(area * rate * (saving ? 0.5 : 1)))
    // Count only background flakes. Spray and falling grains use the same array,
    // but do not need a full counting pass and a separate fading pass each frame.
    while fallingCount < count {
      spawn()
      if initial || fallingCount < count {
        flakes.last!.position.y = .random(in: 0...size.height)
        if !initial { flakes.last!.alpha = 0.02 }
      }
    }
    advanceFlakes(dt: dt, time: time, count: count, temperature: temperature, cursor: p, dx: dx)
  }

  // Sweep the descending path through the exposed ledges. Crossing into a
  // window from the side below its roof does not count as a landing.
  func roofHit(from: CGPoint, to: CGPoint, excluding source: CGWindowID?) -> (Bank, CGFloat)? {
    guard to.y < from.y else { return nil }
    let dx = to.x - from.x
    let dy = to.y - from.y
    var closest = CGFloat.infinity
    var hit: (Bank, CGFloat)?
    for bank in banks where bank.id != source
      && from.y >= bank.edge.minY && (bank.id == 0 || to.y <= bank.edge.minY + 15) {
      var lo: CGFloat = 0
      var hi: CGFloat = 1
      if dx == 0 {
        guard from.x >= bank.edge.minX && from.x <= bank.edge.maxX else { continue }
      } else {
        let a = (bank.edge.minX - from.x) / dx
        let b = (bank.edge.maxX - from.x) / dx
        lo = max(lo, min(a, b))
        hi = min(hi, max(a, b))
      }
      guard lo <= hi && lo < closest else { continue }
      func clearance(_ t: CGFloat) -> CGFloat {
        let x = from.x + dx * t
        return from.y + dy * t - bank.edge.minY - bank.surface(x - bank.edge.minX)
      }
      if clearance(lo) < 0 {
        // A grain earlier in this step may have raised the roof into another
        // grain already above it. This is contact, unlike entering from a side.
        if lo == 0 {
          closest = 0
          hit = (bank, from.x)
        }
        continue
      }
      guard clearance(hi) <= 0 else { continue }
      for _ in 0..<6 {
        let mid = (lo + hi) / 2
        if clearance(mid) > 0 { lo = mid } else { hi = mid }
      }
      if hi < closest {
        closest = hi
        hit = (bank, from.x + dx * hi)
      }
    }
    return hit
  }

  func advanceFlakes(
    dt: Double, time: Double, count: Int = 0, temperature: Double = -3,
    cursor p: CGPoint = .zero, dx: CGFloat = 0
  ) {
    var surplus = fallingCount - count
    gust *= exp(-dt * 1.65)
    // Append secondary particles only after the current simulation step.
    var impacts = [(Bank, Int, Int)]()
    let baseWind = sin(time * 0.48) * 15 + gust + gravity.tilt * 165 + (weather?.wind ?? 0)
    let screenWidth = size.width
    let drag = exp(-1.25 * dt)
    let sprayDrag = exp(-1.8 * dt)
    flakes.removeAll { f in
      let old = f.coveredPoint ?? f.position
      let z = f.depth
      if let bank = f.spillBank,
         banks.contains(where: { $0 === bank }),
         (bank.edge.minX...bank.edge.maxX).contains(old.x) {
        let x = old.x + f.vx * dt
        let lip = f.vx < 0 ? bank.edge.minX : bank.edge.maxX
        if (bank.edge.minX...bank.edge.maxX).contains(x) {
          f.position = CGPoint(x: x, y: bank.edge.minY + bank.surface(x - bank.edge.minX) + 2)
        } else {
          let leavingScreen = x < 0 || x > screenWidth
          f.position = CGPoint(x: min(screenWidth, max(0, x)),
                               y: leavingScreen ? bank.edge.minY - 0.01
                                 : bank.edge.minY + bank.surface(lip - bank.edge.minX) + 2)
          f.spillBank = nil
        }
        f.zRotation -= f.vx * dt * 0.065
        f.isHidden = popupRects.contains { $0.contains(f.position) }
        f.coveredPoint = f.isHidden ? f.position : nil
        return false
      }
      f.spillBank = nil
      if f.source != nil {
        f.age += dt
        f.vy = max(-580, f.vy - 780 * dt)
        f.vx *= drag
        f.zRotation += dt * (f.grainArea == 0 ? sin(f.phase) * 4 : f.spin)
        if f.age > 1.65 && !f.isWindowFall { f.alpha -= dt * 2 }
      } else if f.spray {
        f.vy -= 330 * dt
        f.vx *= sprayDrag
        f.alpha -= dt * 0.87
      } else {
        if surplus > 0 {
          surplus -= 1
          f.alpha -= dt * 2.5
        } else {
          let target = 0.32 + 0.63 * z
          if f.alpha < target { f.alpha = min(target, f.alpha + dt * 2.5) }
        }
        let wind = reduced ? 0 : baseWind + sin(time * 1.4 + f.phase) * 12
        f.vx += (wind * (0.5 + z) - f.vx) * dt * 3
        f.vy = reduced ? -18 : (-25 - z * z * 69) * (temperature > -1 ? 1.24 : 1)
        if !reduced && abs(old.x - p.x) < 58 && abs(old.y - p.y) < 58 { f.vx += dx * 1.4 }
      }
      var point = CGPoint(x: old.x + f.vx * dt, y: old.y + f.vy * dt)
      if f.source == nil && point.x < -5 { point.x += screenWidth + 10 }
      if f.source == nil && point.x > screenWidth + 5 { point.x -= screenWidth + 10 }
      if f.isWindowFall && (point.x < 0 || point.x > screenWidth) {
        point.x = min(screenWidth, max(0, point.x))
        f.vx = 0
      }
      var dead = point.y < -6 || f.alpha <= 0.01
      if f.source != nil && (point.x < -10 || point.x > screenWidth + 10) { dead = true }
      if f.grainArea > 0 && f.vy < 0 {
        if let (bank, x) = roofHit(from: old, to: point, excluding: f.canLandOnSource ? nil : f.source) {
          let localX = x - bank.edge.minX
          if f.isWindowFall {
            let remainder = bank.receiveWindowFall(f.grainArea, at: localX)
            dead = remainder <= 0
            if !dead {
              // The excess keeps its mass and rolls to the nearest open lip.
              let scale = sqrt(remainder / f.grainArea)
              f.grainArea = remainder
              f.size = CGSize(width: f.size.width * scale, height: f.size.height * scale)
              point = CGPoint(x: x, y: bank.edge.minY + bank.surface(localX) + 2)
              f.spillBank = bank
              f.vx = x < bank.edge.midX ? -315 : 315
              f.vy = -60
            }
          } else {
            bank.deposit(f.grainArea, at: localX)
            dead = true
          }
        }
      } else if (!f.spray && z < 0.79) || (f.source != nil && f.vy < 0) {
        for b in banks
        where f.source != b.id && old.y >= b.edge.minY && (b.id == 0 || point.y <= b.edge.minY + 16)
          && old.x >= b.edge.minX
          && old.x <= b.edge.maxX
        {
          let i = b.index(old.x)
          if point.y <= b.edge.minY + b.surfaceHeight(i) {
            if !reduced && f.source != nil && f.vy < -240 && b.id != 0 && f.generation < 2
              && b.heights[i] > 1 && time >= b.nextImpact
            {
              b.nextImpact = time + 0.09
              impacts.append((b, i, f.generation + 1))
            } else {
              b.land(i)
            }
            dead = true
            break
          }
        }
      }
      if dead {
        if !f.spray { fallingCount -= 1 }
        if f.grainArea > 0 { airborneGrains -= 1 }
        f.removeFromParent()
        if spareFlakes.count < 192 { spareFlakes.append(f) }
      } else {
        let hidden =
          popupRects.contains { $0.contains(point) }
          || ((f.behind || (!f.spray && z < 0.26)) && frames.values.contains { $0.contains(point) })
        if hidden {
          if f.coveredPoint == nil { f.isHidden = true }
          f.coveredPoint = point
        } else {
          if f.coveredPoint != nil {
            f.coveredPoint = nil
            f.isHidden = false
          }
          f.position = point
        }
      }
      return dead
    }
    for (bank, index, generation) in impacts {
      shed(bank, fraction: 1, velocity: .zero, offset: .zero, around: index, generation: generation)
    }
    if time >= nextDraw || time < gravity.movingUntil || !impacts.isEmpty {
      if let floor = banks.first, floor.id == 0 && floor.edge.minY == 0, maple != nil {
        updateMapleFootprint(on: floor)
      }
      for bank in banks { bank.redraw() }
      nextDraw = time + (quiet ? 0.2 : 0.1)
    }
    settleMaple(dt: dt)
  }
}
