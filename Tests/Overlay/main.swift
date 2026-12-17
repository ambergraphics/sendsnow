import Cocoa
import SpriteKit

// Isolate the simulation budget from the user's active app and actual power source.
_ = NSApplication.shared
checkWindowSnapshotFixtures()
checkWindowDrifts()
checkWindowFallLanding()
checkBallGestures()
checkCapFall()
checkTopEdge()
checkSmoothCapEdges()
if CommandLine.arguments.contains("--native-windows") { checkNativeWindowSnapshots() }
let scene = Snow(size: CGSize(width: 1000, height: 1000))
scene.nextPowerCheck = 100
scene.density = 1
scene.update(1)
precondition(scene.frameLimit == 30 && scene.flakes.count == 112)
scene.flakes.forEach { $0.position.y = 500 }
scene.lightOverlay = true
for step in 1...20 { scene.update(1 + Double(step)/20) }
precondition(scene.frameLimit == 15 && scene.flakes.count == 56)
scene.lightOverlay = false
scene.update(2.04)
precondition(scene.frameLimit == 30 && scene.flakes.count == 112)
scene.flakes.forEach { $0.position.y = 500 }
scene.energySaving = true
for step in 1...20 { scene.update(2.04 + Double(step)/20) }
precondition(scene.frameLimit == 20 && scene.flakes.count == 56)
print("PASS: regular 30/112, Figma 15/56, regular 30/112, battery 20/56 (fps/particles)")

let gradient = (0...100).map { Snow.flakeRate(percent:$0) }
precondition(gradient[0] == 0 && gradient[20] == 48 && gradient[50] == 112 && gradient[100] == 230)
precondition(zip(gradient, gradient.dropFirst()).allSatisfy { $0 < $1 })
let meter = Snow(size: CGSize(width:1000,height:1000))
meter.nextPowerCheck = 100
meter.intensityPercent = 100
meter.update(1)
precondition(meter.flakes.count == 230)
meter.intensityPercent = 0
for i in 1...60 { meter.update(1 + Double(i)/30) }
precondition(meter.flakes.isEmpty)
meter.intensityPercent = 50
meter.update(3.03)
precondition(meter.flakes.count == 112)
print("PASS: 101 slider positions, fade to zero and restore")

// A burst of slow display callbacks should ease off and then recover.
let slow = Snow(size: CGSize(width: 1920, height: 1080))
slow.nextPowerCheck = 100
slow.density = 2
for i in 0...12 { slow.update(1 + Double(i) / 15) }
precondition(slow.quiet && slow.flakes.count <= 140 && slow.frameLimit <= 15)
for i in 1...96 { slow.update(1.8 + Double(i) / 15) }
precondition(!slow.lightOverlay)
slow.update(9.0)
for i in 1...180 { slow.update(9.0 + Double(i) / 30) }
precondition(!slow.quiet && slow.frameLimit == 30)
print("PASS: missed frame backoff and recovery")

// The cat can be attached before the first window scan. The surface remains
// continuous across both paws even when the underlying samples form a valley.
do {
  let test = Snow(size: CGSize(width: 360, height: 200))
  let maple = PetSprite(name: "companion")
  maple.position = CGPoint(x: 110, y: 0)
  test.addChild(maple)
  test.maple = maple
  let bottom = maple.position.y
  let floor = Bank(CGRect(x: 0, y: 0, width: 360, height: 1))
  let roof = Bank(CGRect(x: 40, y: 80, width: 200, height: 1), id: 8)
  floor.heights = floor.heights.indices.map { $0.isMultiple(of: 2) ? 4 : 12 }
  let before = floor.heights
  test.banks = [floor, roof]
  let contact = floor.pawPrint!
  precondition(roof.pawPrint == nil && floor.heights == before && maple.position.y > bottom)
  for x in [98.0, 110, 125] {
    precondition(abs(maple.position.y - bottom - floor.surface(x)) < 0.0001)
  }
  test.sweep(CGPoint(x: 115, y: 5), dx: 36)
  precondition(floor.heights[contact] == before[contact])
  test.sweep(CGPoint(x: 210, y: 5), dx: 36)
  precondition(floor.heights[35] < before[35])
  for _ in 0..<90 { _ = floor.slide(drive: 0.7, dt: 1.0 / 60, in: test) }
  for i in contact { precondition(floor.heights[i] >= before[i]) }
  test.clearSnow()
  let oldHeight = maple.position.y
  test.advanceFlakes(dt: 1.0 / 60, time: 1)
  precondition(maple.position.y < oldHeight && maple.position.y > bottom)
  for i in 1...14 { test.advanceFlakes(dt: 1.0 / 60, time: 1 + Double(i) / 60) }
  precondition(maple.position.y == bottom)
  for i in contact { floor.land(i) }
  test.advanceFlakes(dt: 1.0 / 30, time: 2)
  precondition(maple.position.y > bottom && abs(maple.position.y - bottom - floor.surface(110)) < 0.0001)
  test.reduced = true
  test.clearSnow()
  test.advanceFlakes(dt: 1.0 / 30, time: 3)
  precondition(maple.position.y == bottom)
  maple.position.x = 275
  maple.xScale = -1
  for i in floor.index(250)...floor.index(305) { floor.land(i) }
  test.advanceFlakes(dt: 1.0 / 30, time: 4)
  precondition(floor.pawPrint == floor.index(251)...floor.index(305))
  precondition(abs(maple.position.y - bottom - floor.surface(275)) < 0.0001)
  let oldPaws = maple.position
  precondition(test.pickUpMaple() == oldPaws && floor.pawPrint == nil)
  let heldPoint = CGPoint(x: 178, y: 145)
  test.carryMaple(to: heldPoint)
  test.advanceFlakes(dt: 1.0 / 30, time: 5)
  precondition(maple.held && maple.position == heldPoint && floor.pawPrint == nil)
  test.putDownMaple()
  precondition(!maple.held && maple.position.x == heldPoint.x && maple.position.y < 15)
  precondition(floor.pawPrint?.contains(floor.index(178)) == true)
  test.maple = nil
  precondition(floor.pawPrint == nil)
  print("PASS: Maple supports her weight, releases the snow when lifted, and lands after drop")
}

// Independent of the renderer's frame rate: dwell, choose an in-bounds
// destination, and leave the last pose on the ground before the next outing.
do {
  for x: CGFloat in [96, 330, 804] {
    var wander = MapleWander()
    let bounds: ClosedRange<CGFloat> = 96...804
    precondition(wander.plan(from: x, within: bounds, at: 0) == nil)
    precondition(wander.plan(from: x, within: bounds, at: 4.9) == nil)
    wander.deferWalk(at: 8)
    precondition(wander.plan(from: x, within: bounds, at: 17.9) == nil)
    let trip = wander.plan(from: x, within: bounds, at: 18)!
    precondition(trip.from == x && bounds.contains(trip.to) && abs(trip.to - x) >= 100)
    precondition(wander.plan(from: trip.to, within: bounds, at: 19 + trip.duration) == nil)
    for (part, keys) in trip.tracks {
      precondition(keys.first?.time == 0 && keys.last?.time == trip.duration)
      precondition(zip(keys, keys.dropFirst()).allSatisfy { $0.time < $1.time })
      precondition(keys.last?.point == .zero && keys.last?.opacity == part.restingOpacity)
    }
  }
  print("PASS: Maple's rests, bounded strolls, pauses and final planted pose")
}

func mass(_ bank: Bank) -> CGFloat {
  bank.heights.reduce(0, +) * bank.step
}

func centerOfMass(_ bank: Bank) -> CGFloat {
  let firstMoment = bank.heights.enumerated().reduce(CGFloat.zero) {
    $0 + CGFloat($1.offset) * $1.element
  }
  return firstMoment * bank.step * bank.step / mass(bank)
}

func mound(_ i: Int, at center: Int, width: Int, height: CGFloat) -> CGFloat {
  let x = min(1, CGFloat(abs(i - center)) / CGFloat(width))
  return height * (1 + cos(.pi * x)) / 2
}

// Two separated ridges, far from either edge. A slip moves the surface,
// preserves the buried cores and leaves two distinct heaps after settling.
for direction in [-1.0, 1.0] {
  var shifts = [CGFloat]()
  for rate in [20, 30, 60, 120] {
    let test = Snow(size: CGSize(width: 1000, height: 1000))
    let bank = Bank(CGRect(x: 12, y: 120, width: 720, height: 1), id: 64)
    test.banks = [bank]
    bank.heights = bank.heights.indices.map { i in
      mound(i, at: 44, width: 8, height: 12) + mound(i, at: 76, width: 6, height: 10)
    }
    let original = bank.heights
    let area = mass(bank)
    let start = centerOfMass(bank)
    let dt = 1 / Double(rate)
    for frame in 1...(4 * rate) {
      test.last = Double(frame) * dt
      let lean = frame <= 2 * rate ? 0.6 * direction : 0
      test.gravity.tick(scene: test, dt: dt, time: test.last, lean: lean, lid: nil, bumps: 0)
      precondition(bank.node.position == bank.edge.origin)
      precondition(bank.heights.allSatisfy { $0 >= 0 && $0 <= 15.0001 })
      precondition(abs(mass(bank) - area) < 0.001)
    }
    let shift = (centerOfMass(bank) - start) * direction
    precondition(shift > 0.25 && shift < 60)
    precondition(bank.heights[44] > 1 && bank.heights[76] > 1)
    precondition(bank.heights[34...54].max()! > 4 && bank.heights[66...86].max()! > 4)
    precondition(bank.heights[58...62].max()! < 2)
    precondition(original.indices.contains { bank.heights[$0] > original[$0] + 0.25 })
    shifts.append(shift)
    test.reduced = true
    let frozen = bank.heights
    for frame in 1...rate {
      test.gravity.tick(scene: test, dt: dt, time: 4 + Double(frame) * dt,
                        lean: -direction, lid: nil, bumps: frame)
    }
    precondition(bank.heights == frozen && test.gravity.speed == 0)
  }
  print("Drift center travel at 20/30/60/120 fps, direction", direction, shifts)
  precondition(shifts.max()! - shifts.min()! <= max(1.25, 0.2 * shifts.max()!))
}
print("PASS: downhill transfer, retained cores, distinct heaps, mass and frame-rate stability")

for change in [-8.0, 8.0] {
  let test = Snow(size: CGSize(width: 720, height: 360))
  test.lightOverlay = true
  let floor = Bank(CGRect(x: 0, y: 0, width: 720, height: 1))
  let roof = Bank(CGRect(x: 48, y: 150, width: 432, height: 1), id: 76)
  roof.heights = roof.heights.map { _ in 12 }
  test.banks = [floor, roof]
  let initial = mass(roof)
  let floorMass = mass(floor)
  for (i, lid) in [105.0, 104, 108, 99].enumerated() {
    test.gravity.tick(scene: test, dt: 1.0 / 30, time: 1 + Double(i) / 30,
                      lean: i.isMultiple(of: 2) ? 0.09 : -0.09, lid: lid, bumps: i)
  }
  precondition(test.flakes.isEmpty && mass(roof) == initial)
  test.gravity.tick(scene: test, dt: 1.0 / 30, time: 1.16, lean: 0,
                    lid: 105 + change, bumps: 4)
  let grains = test.flakes
  let released = grains.reduce(0) { $0 + $1.grainArea }
  precondition(released > 100 && grains.count <= 8 && mass(floor) == floorMass)
  precondition(grains.allSatisfy { $0.vy < 0 && $0.behind == (change > 0) })
  precondition(abs(initial - mass(roof) - released) < 0.001)
  test.gravity.tick(scene: test, dt: 1.0 / 30, time: 1.2, lean: 0,
                    lid: 105 + change, bumps: 4)
  precondition(test.flakes.count == grains.count)
}
print("PASS: deliberate opening and closing shed a deeper loose layer; hinge jitter and stationary angle leave roofs intact")

for (id, direction) in [(CGWindowID(7), -1.0), (CGWindowID(5), 1.0)] {
  let test = Snow(size: CGSize(width: 720, height: 360))
  test.lightOverlay = true
  let roof = Bank(CGRect(x: 48, y: 150, width: 432, height: 1), id: id)
  roof.heights = roof.heights.map { _ in 10 }
  test.banks = [roof]
  let initial = mass(roof)
  let downhill = direction < 0 ? roof.edge.minX : roof.edge.maxX
  for frame in 1...90 {
    let lean = frame <= 10 ? 0.09 : 0.53
    test.gravity.tick(scene: test, dt: 1.0 / 30, time: Double(frame) / 30,
                      lean: lean * direction, lid: nil, bumps: 0)
    if frame <= 10 { precondition(test.flakes.isEmpty && mass(roof) == initial) }
  }
  let released = test.flakes.reduce(0) { $0 + $1.grainArea }
  precondition(released > 5 && test.flakes.count <= 14)
  precondition(test.flakes.allSatisfy { abs($0.position.x - downhill) <= 2 && $0.vx * direction > 0 })
  precondition(abs(initial - mass(roof) - released) < 0.001)
  precondition(zip(roof.heights, roof.peaks).allSatisfy { $0 >= 0.60 + 0.22 * $1 - 0.001 })
}
print("PASS: sustained tilt sheds more from either downhill lip while preserving the packed layer and grain cap")

// Follow the first loose grains all the way to the lower ledge. No incoming
// snowfall or additional tilt during flight, so both profiles must balance.
do {
  let test = Snow(size: CGSize(width: 540, height: 200))
  test.intensityPercent = 0
  let upper = Bank(CGRect(x: 48, y: 90, width: 240, height: 1), id: 12)
  let lower = Bank(CGRect(x: 0, y: 20, width: 540, height: 1), id: 20)
  upper.heights = upper.heights.indices.map { mound($0, at: 39, width: 7, height: 12) }
  lower.heights = lower.heights.map { _ in 0 }
  test.banks = [upper, lower]
  let area = mass(upper)
  let dt = 1.0 / 30
  for frame in 1...90 {
    test.last = Double(frame) * dt
    test.gravity.tick(scene: test, dt: dt, time: test.last, lean: 0.9, lid: nil, bumps: 0)
    if test.flakes.contains(where: { $0.grainArea > 0 }) { break }
  }
  let spilled = test.flakes.reduce(CGFloat.zero) { $0 + $1.grainArea }
  precondition(spilled > 0 && abs(mass(upper) + spilled - area) < 0.001)
  for _ in 1...30 {
    test.last += dt
    test.advanceFlakes(dt: dt, time: test.last)
  }
  precondition(abs(mass(lower) - spilled) < 0.001)
  print("PASS: loose grains settle on a lower window without losing mass")
}

// Optional filmstrip from real SpriteKit frames, including a fall to a lower window.
if CommandLine.arguments.contains("--preview") {
  let test = Snow(size: CGSize(width: 380, height: 104))
  let view = SKView(frame: CGRect(origin: .zero, size: test.size))
  test.backgroundColor = NSColor(srgbRed: 0.13, green: 0.20, blue: 0.35, alpha: 1)
  test.nextPowerCheck = 100
  test.intensityPercent = 0
  let upper = Bank(CGRect(x: 8, y: 62, width: 288, height: 1), id: 12)
  let lower = Bank(CGRect(x: 145, y: 12, width: 225, height: 1), id: 20)
  upper.heights = upper.heights.indices.map { i in
    let left = mound(i, at: 5, width: 5, height: 9) + mound(i, at: 16, width: 8, height: 12)
    let right = mound(i, at: 31, width: 6, height: 10) + mound(i, at: 46, width: 8, height: 13)
    return 1.2 + left + right
  }
  lower.heights = lower.heights.map { $0 * 0.4 }
  test.banks = [upper, lower]
  for bank in test.banks {
    bank.dirty = true
    bank.redraw()
    test.addChild(bank.node)
    let window = SKSpriteNode(color: NSColor(white: 0.12, alpha: 0.9),
      size: CGSize(width: bank.edge.width, height: 24))
    window.position = CGPoint(x:bank.edge.midX,y:bank.edge.minY-12)
    window.zPosition = -2
    test.addChild(window)
  }
  var ready = false
  SKTexture.preload([test.dot]) { ready = true }
  let timeout = Date().addingTimeInterval(4)
  while !ready && Date() < timeout {
    RunLoop.main.run(until: Date().addingTimeInterval(0.02))
  }
  let sampleFrames = [0, 15, 30, 51, 75, 120]
  let film = NSImage(size:CGSize(width:380,height:104*sampleFrames.count))
  film.lockFocus()
  for frame in 0...sampleFrames.last! {
    let t = Double(frame)/30
    if frame > 0 {
      test.last = t
      test.gravity.tick(scene: test, dt: 1.0 / 30, time: t, lean: frame <= 75 ? 0.8 : 0,
                        lid: nil, bumps: 0)
      test.advanceFlakes(dt: 1.0 / 30, time: t)
      test.banks.forEach { $0.redraw() }
    }
    if let j = sampleFrames.firstIndex(of:frame),
       let texture = view.texture(from:test,crop:CGRect(origin:.zero,size:test.size)) {
      let target = CGRect(x:0,y:104*(sampleFrames.count-1-j),width:380,height:104)
      NSGraphicsContext.current!.cgContext.draw(texture.cgImage(),in:target)
    }
  }
  film.unlockFocus()
  let png = NSBitmapImageRep(data:film.tiffRepresentation!)!.representation(using:.png,properties:[:])!
  try! png.write(to: URL(fileURLWithPath: "build/drift-strip.png"))
}
