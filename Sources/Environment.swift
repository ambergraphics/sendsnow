import Cocoa
import IOKit.ps
import SpriteKit

// WindowServer doesn't label Chrome's suggestions as popovers. Detect an inset
// child against the larger, lower window from the same process, in front-to-back order.
func splitSurfaces(_ surfaces: [Surface], in bounds: CGRect? = nil) -> (windows: [Surface], popups: [CGRect]) {
  var windows = [Surface]()
  var popups = [CGRect]()
  for (i, s) in surfaces.enumerated() where bounds?.intersects(s.frame) != false {
    let r = s.frame
    // A window outline can be a separate, fully opaque compositor surface
    // with sparse content. Its bounds tightly wrap the real window behind it.
    let outline = s.layer == 0 && s.pid != 0 && surfaces.dropFirst(i + 1).contains { parent in
      guard parent.pid == s.pid, parent.layer == 0 else { return false }
      let w = parent.frame
      let margins = [w.minX - r.minX, r.maxX - w.maxX, w.minY - r.minY, r.maxY - w.maxY]
      return margins.allSatisfy { (-1...14).contains($0) }
        && margins.filter { $0 >= 1 }.count >= 3
    }
    if outline { continue }
    let inset = surfaces.dropFirst(i + 1).contains { parent in
      let w = parent.frame
      guard s.pid != 0, parent.pid == s.pid, parent.layer == 0,
        r.minX >= w.minX - 12, r.maxX <= w.maxX + 12,
        r.height < w.height, r.maxY <= w.maxY + 12
      else { return false }
      let top = w.maxY - r.maxY
      // Browser child panels can span the whole toolbar, including its shadow.
      let toolbarPanel = top >= 12 && top < 152 && r.minY >= w.minY - 12
      let attached = top < 152 && r.height < w.height * 0.88
      let small = w.contains(r) && (r.height < 210 || r.width < 330)
      return toolbarPanel || attached || small
    }
    if inset || s.layer != 0 || r.width < 126 || r.height < 76 {
      popups.append(r)
    } else {
      windows.append(s)
    }
  }
  return (windows, popups)
}

final class Gravity {
  var tilt = 0.0
  var speed = 0.0
  private(set) var movingUntil = 0.0
  var angle: Double?
  var serial: Int?
  var bumpsEnabled = false
  var experimentalCapFall = false
  private var lastCapTilt = 0
  private var tiltSnow = [ObjectIdentifier: TiltCap]()
  private var nextTiltScan = 0.0
  private enum TiltCap {
    case waiting(baseline: CGFloat)
    case falling(remaining: CGFloat, startedAt: Double)
  }
  private var fallingCaps = [CapFall]()
  private struct CapFall {
    let bank: Bank
    let behind: Bool
    var low: Int
    var high: Int
  }
  private var held = 0.0
  private var direction = 0
  private func settle() {
    held = 0
    speed = 0
    direction = 0
  }
  var lastPour = -Double.infinity
  var nextGust = 0.0
  var melt = 0.0

  func cancelCapFall() {
    fallingCaps.removeAll()
    lastCapTilt = 0
    tiltSnow.removeAll()
    nextTiltScan = 0
  }

  private func scanTiltCaps(in scene: Snow, at time: Double, starting: Bool,
                            excluding shedding: Set<ObjectIdentifier>) {
    guard starting || time >= nextTiltScan else { return }
    nextTiltScan = time + 0.18
    let roofs = scene.banks.filter { $0.id != 0 && $0.id != UInt32.max }
    let present = Set(roofs.map(ObjectIdentifier.init))
    tiltSnow = tiltSnow.filter { present.contains($0.key) }
    for bank in roofs {
      let key = ObjectIdentifier(bank)
      guard !shedding.contains(key) else { continue }
      if case .falling = tiltSnow[key] { continue }
      let mass = bank.looseSnowArea()
      let baseline: CGFloat
      if case let .waiting(snow) = tiltSnow[key] {
        baseline = min(snow, mass)
      } else {
        baseline = mass
      }
      tiltSnow[key] = .waiting(baseline: baseline)
      // Start a new burst only after a visible ridge and a meaningful gain
      // over the snow that remained when the previous burst ended.
      let needed = starting ? 60 : max(100, min(260, bank.edge.width * 0.65))
      let accumulated = starting ? mass : mass - baseline
      guard accumulated >= needed, bank.visibleLooseSnow() >= 60 else { continue }
      bank.nextTiltClumpArea = 0
      bank.tiltRollTime = 0
      bank.nextTiltBreak = 0.27
      tiltSnow[key] = .falling(remaining: mass, startedAt: time)
    }
  }

  private func loosenCaps(in scene: Snow, behind: Bool) {
    let queued = Set(fallingCaps.map { ObjectIdentifier($0.bank) })
    for bank in scene.banks where bank.id != 0 && bank.id != UInt32.max
      && !queued.contains(ObjectIdentifier(bank)) && bank.visibleLooseSnow() >= 60 {
      fallingCaps.append(CapFall(bank: bank, behind: behind, low: 0, high: bank.heights.count - 1))
      tiltSnow.removeValue(forKey: ObjectIdentifier(bank))
    }
  }

  private func shedCaps(in scene: Snow, at time: Double) {
    guard !fallingCaps.isEmpty, scene.remainingGrainBudget > 0 else { return }
    let visible = Set(scene.banks.map(ObjectIdentifier.init))
    var emitted = 0
    // Alternate banks under the same particle budget as the other snow effects.
    for _ in 0..<12 {
      guard !fallingCaps.isEmpty, emitted < 6, scene.remainingGrainBudget > 0 else { break }
      var fall = fallingCaps.removeFirst()
      let bank = fall.bank
      guard visible.contains(ObjectIdentifier(bank)) else { continue }
      let count = min(fall.high - fall.low + 1, Int.random(in: 2...6))
      let fromLeft = Bool.random()
      let span = fromLeft ? fall.low..<(fall.low + count) : (fall.high - count + 1)..<(fall.high + 1)
      var depth: CGFloat = 0
      var weightedX: CGFloat = 0
      var crest: CGFloat = 0
      for i in span {
        let loose = max(0, bank.heights[i] - bank.thinCap(at: i))
        depth += loose
        weightedX += loose * CGFloat(i)
        crest = max(crest, bank.heights[i])
      }
      let area = depth * bank.step
      if area >= Bank.minimumCapClump {
        let point = CGPoint(x: bank.edge.minX + weightedX / depth * bank.step,
                            y: bank.edge.minY + crest * .random(in: 0.60...0.86))
        guard scene.spawnCapBreak(at: point, area: area, source: bank.id,
                                  vx: .random(in: -54...54), vy: -.random(in: 54...156),
                                  behind: fall.behind) else {
          fallingCaps.insert(fall, at: 0)
          break
        }
        for i in span { bank.heights[i] = min(bank.heights[i], bank.thinCap(at: i)) }
        bank.dirty = true
        emitted += 1
      }
      if fromLeft { fall.low += count } else { fall.high -= count }
      if fall.low <= fall.high { fallingCaps.append(fall) }
    }
    if emitted > 0 { movingUntil = time + 0.12 }
  }

  func tick(scene: Snow, dt: Double, time: Double, lean: Double, lid: Double?, bumps: Int) {
    guard !scene.reduced else {
      cancelCapFall()
      tilt = 0
      settle()
      movingUntil = 0
      for bank in scene.banks { bank.stopSlide() }
      angle = lid
      serial = bumps
      return
    }
    tilt = lean
    if nextGust == 0 { nextGust = time + Double.random(in: 28...60) }
    if time >= nextGust {
      nextGust = 0
      scene.gust = Bool.random() ? 130 : -130
    }
    if abs(scene.gust) > 110 && time - lastPour > 2 {
      for b in scene.banks where b.id != 0 {
        scene.shed(b, fraction: 0.055, velocity: CGVector(dx: scene.gust, dy: 140), offset: .zero)
      }
      lastPour = time
    }
    let previousBump = serial
    serial = bumps
    if bumpsEnabled, let previousBump, previousBump != bumps {
      for b in scene.banks {
        scene.shed(b, fraction: 0.055, velocity: CGVector(dx: lean * 120, dy: 105), offset: .zero)
      }
    }
    if let lid, let previous = angle {
      let change = abs(lid - previous)
      if change >= 8 {
        angle = lid
        if experimentalCapFall {
          loosenCaps(in: scene, behind: lid > previous)
        } else {
          let depth = min(6.5, 3.8 + change * 0.11)
          let fraction = min(1, 0.64 + change * 0.012)
          for b in scene.banks where b.id != 0 && scene.remainingGrainBudget > 0 {
            let start = scene.flakes.count
            scene.shed(b, fraction: fraction, velocity: .zero, offset: .zero,
                       fallingSpeed: 90, depthLimit: depth, maxGrains: 8, spread: true)
            if lid > previous {
              for f in scene.flakes[start...] { f.behind = true }
            }
          }
        }
      }
    } else {
      angle = lid
    }
    // Static friction needs a sustained tilt.
    let strength = abs(lean)
    let threshold = held >= 0.10 ? 0.045 : 0.12
    let intent = strength < threshold ? 0 : (lean > 0 ? 1 : -1)
    if direction != intent {
      direction = intent
      held = 0
    }
    let previousHold = held
    if intent != 0 { held += dt }
    let shedding = Set(fallingCaps.map { ObjectIdentifier($0.bank) })
    if experimentalCapFall {
      if strength < 0.22 || lastCapTilt != intent {
        lastCapTilt = 0
        tiltSnow.removeAll()
      }
      if strength >= 0.32 && held > 0.10 {
        let starting = lastCapTilt == 0
        lastCapTilt = intent
        scanTiltCaps(in: scene, at: time, starting: starting, excluding: shedding)
      }
      shedCaps(in: scene, at: time)
    }

    // Ease into a sustained lean, brake quickly when the laptop levels out.
    // Keep substeps short even on a busy display. Render only once per frame.
    guard speed != 0 || (intent != 0 && held > 0.10) else { return }
    let accelerating = intent == 0 ? 0 : min(dt, max(0, held - max(previousHold, 0.10)))
    let target = accelerating > 0 ? lean : 0
    let duration = accelerating > 0 ? accelerating : dt
    let steps = max(1, Int(ceil(duration * 60 - 1e-8)))
    let interval = duration / Double(steps)
    let response = 1 - exp(-interval / (accelerating > 0 ? 0.27 : 0.085))
    if !tiltSnow.isEmpty {
      for bank in scene.banks where bank.id != 0 && bank.id != UInt32.max
        && !shedding.contains(ObjectIdentifier(bank)) {
        let key = ObjectIdentifier(bank)
        guard case let .falling(remaining, startedAt) = tiltSnow[key] else { continue }
        if time - startedAt >= max(7, bank.edge.width / 60 + 3) {
          tiltSnow[key] = .waiting(baseline: bank.looseSnowArea())
          continue
        }
        let roll = bank.rollCap(drive: lean, dt: dt, releaseLimit: time == startedAt ? 0 : remaining, in: scene)
        let left = remaining - roll.released
        tiltSnow[key] = left >= Bank.minimumCapClump
          ? .falling(remaining: left, startedAt: startedAt) : .waiting(baseline: bank.looseSnowArea())
        if roll.moved { movingUntil = time + 0.12 }
      }
    }
    for _ in 0..<steps {
      speed += (target - speed) * response
      if target == 0 && abs(speed) < 0.025 {
        speed = 0
        for bank in scene.banks { bank.stopSlide() }
        break
      }
      for bank in scene.banks where !shedding.contains(ObjectIdentifier(bank))
        && (!experimentalCapFall || bank.id == 0 || bank.id == UInt32.max) {
        if bank.slide(drive: speed, dt: interval, in: scene, spillsFromLip: !experimentalCapFall) {
          movingUntil = time + 0.12
        }
      }
    }
  }
}

func batteryPower() -> Bool {
  guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
    let source = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
  else { return false }
  return (source as String) == "Battery Power"
}
