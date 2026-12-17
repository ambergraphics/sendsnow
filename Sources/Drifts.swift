import Cocoa
import SpriteKit

// The height field holds all the snow on a ledge. Only grains that actually
// clear its lip need a sprite. Unlike a liquid, a bank can rest on a slope.
extension Bank {
  func surface(_ x: CGFloat) -> CGFloat {
    let u = min(CGFloat(heights.count - 1), max(0, x / step))
    let i = min(heights.count - 2, Int(u))
    let left = surfaceHeight(i)
    return left + (surfaceHeight(i + 1) - left) * (u - CGFloat(i))
  }

  @discardableResult
  func deposit(_ area: CGFloat, at x: CGFloat, reach: Int = 4) -> CGFloat {
    let center = index(edge.minX + x)
    var left = area / step
    // Settle into a nearby pocket, without flattening the rest of the ridge.
    for d in 0...min(reach, heights.count - 1) {
      for i in (d == 0 ? [center] : [center - d, center + d]) where heights.indices.contains(i) {
        let amount = min(max(0, 15 - heights[i]), left)
        heights[i] += amount
        if amount > 0 { dirty = true }
        left -= amount
        if left <= 0.0001 { return 0 }
      }
    }
    return left * step
  }

  func receiveWindowFall(_ area: CGFloat, at x: CGFloat) -> CGFloat {
    let remaining = deposit(area, at: x, reach: id == 0 ? 12 : 4)
    if id != 0 || remaining <= 0 { return remaining }
    // The desktop can grow deeper. The 15 pt roof limit protects the
    // menu strip, so it only applies to windows.
    let center = index(edge.minX + x)
    let span = max(0, center - 6)...min(heights.count - 1, center + 6)
    let rise = remaining / (step * CGFloat(span.count))
    for i in span { heights[i] += rise }
    dirty = true
    return 0
  }

  func thinCap(at index: Int) -> CGFloat { 0.85 + 0.15 * cos(CGFloat(index) * 0.43) }

  func looseSnowArea() -> CGFloat {
    heights.indices.reduce(CGFloat.zero) { $0 + max(0, heights[$1] - thinCap(at: $1)) } * step
  }

  // Thin residue and isolated grains do not form a visible, unstable cap.
  func visibleLooseSnow() -> CGFloat {
    var thickRun: CGFloat = 0
    var visible = false
    var loose: CGFloat = 0
    for (i, height) in heights.enumerated() {
      thickRun = height >= 2.8 ? thickRun + step : 0
      visible = visible || thickRun >= 12
      loose += max(0, height - thinCap(at: i))
    }
    return visible ? loose * step : 0
  }

  static let minimumCapClump: CGFloat = 22

  func rollCap(drive: CGFloat, dt: CGFloat, releaseLimit: CGFloat, in scene: Snow)
    -> (moved: Bool, released: CGFloat)
  {
    let direction = drive < 0 ? -1 : 1
    let lip = direction > 0 ? heights.count - 1 : 0
    let uphill = direction > 0 ? 0 : heights.count - 1
    let elapsed = min(dt, 0.075)
    let steps = max(1, Int(ceil(elapsed * 60 - 1e-8)))
    let interval = elapsed / CGFloat(steps)
    let pull = abs(drive)
    let speed = 61 + 87 * pull
    let advance = min(0.58, speed * interval / step)
    let response = 1 - exp(-interval / 0.10)
    if tiltRollTime == 0 {
      for i in tiltMobility.indices { tiltMobility[i] = 0 }
    }
    tiltRollTime += elapsed
    var changed = false
    for _ in 0..<steps {
      for i in stride(from: lip - direction, through: uphill, by: -direction) {
        let j = i + direction
        let previous = i == uphill ? i : i - direction
        let loose = max(0, heights[i] - thinCap(at: i))
        let ahead = max(0, heights[j] - thinCap(at: j))
        // A mound presses on the snow downhill. Once it yields, existing
        // motion carries through the next part of the mound with less drag.
        let resistance = (friction[previous] + 2 * friction[i] + friction[j]) * 0.25
        let pressure = loose - ahead
        let follow = i == uphill ? 0 : tiltMobility[previous]
        let force = 0.58 + 1.24 * pull + 0.11 * pressure + 0.20 * loose
        let stick = 0.45 + 1.1 * resistance - 0.38 * follow - 0.28 * tiltMobility[i]
        // A cap that has already yielded carries its thinning tail to the
        // lip. The packed layer never enters this moving material.
        let target = min(1, max(0.47, (force - stick) / 2.8))
        tiltMobility[i] += (target - tiltMobility[i]) * response
        let moved = min(max(0, 15 - heights[j]), loose * advance * tiltMobility[i])
        guard moved > 0.0005 else { continue }
        heights[i] -= moved
        heights[j] += moved
        changed = true
      }
    }
    var released: CGFloat = 0
    if tiltRollTime >= nextTiltBreak && releaseLimit >= Self.minimumCapClump
      && scene.remainingGrainBudget > 0 {
      let width = min(5, heights.count)
      let edgeSnow = max(0, heights[lip] - thinCap(at: lip)) * step
      if nextTiltClumpArea == 0 {
        let ridge = (0..<width).reduce(CGFloat.zero) { total, offset in
          let i = lip - direction * offset
          return total + max(0, heights[i] - thinCap(at: i)) * step
        }
        let fraction: CGFloat = .random(in: 0.27...0.69)
        nextTiltClumpArea = max(48, min(235, ridge * fraction))
      }
      let target = min(releaseLimit, max(Self.minimumCapClump, min(nextTiltClumpArea, releaseLimit * 0.76)))
      var toBreak = [(Int, CGFloat)]()
      var area: CGFloat = 0
      for offset in 0..<width {
        let i = lip - direction * offset
        let loose = max(0, heights[i] - thinCap(at: i)) * step
        let amount = min(loose, target - area)
        if amount > 0 { toBreak.append((i, amount / step)) }
        area += amount
        if area >= target - 0.001 { break }
      }
      let x = direction > 0 ? edge.maxX : edge.minX
      let point = CGPoint(x: x, y: edge.minY + heights[lip] * 0.76)
      let exitSpeed = 23 + 0.55 * speed * tiltMobility[lip - direction]
      if edgeSnow >= min(12, target * 0.24), area >= target - 0.001,
        scene.spawnCapBreak(at: point, area: area, source: id,
                            vx: CGFloat(direction) * exitSpeed, vy: -.random(in: 3...17), rolling: true)
      {
        for (i, depth) in toBreak { heights[i] -= depth }
        released = area
        nextTiltClumpArea = 0
        nextTiltBreak = tiltRollTime + .random(in: 0.16...0.34)
        changed = true
      }
    }
    if changed { dirty = true }
    return (changed, released)
  }

  // Sweep uphill, so newly arrived material cannot traverse multiple cells
  // in one substep. The frozen base and rough patches pin small hummocks.
  func slide(drive: CGFloat, dt: CGFloat, in scene: Snow, spillsFromLip: Bool = true) -> Bool {
    let direction = drive < 0 ? -1 : 1
    let pull = abs(drive)
    let end = direction > 0 ? heights.count - 1 : 0
    var moved = false
    if slideDirection != direction {
      stopSlide()
      slideDirection = direction
    }
    for i in stride(from: end, through: direction > 0 ? 0 : heights.count - 1, by: -direction) {
      let loose = heights[i] - (0.60 + 0.22 * peaks[i])
      if loose < 0.03 || pawPrint?.contains(i) == true {
        flowing[i] = false
        continue
      }
      let j = i + direction
      let lip = i == end
      if lip && (id == 0 || pull < 0.12 || !spillsFromLip) { continue }
      let slope = lip ? 0.23 : (heights[i] - heights[j]) / step
      // On a deliberate lean, loosen the exposed downhill edge before
      // increasing the flow through the interior of the bank.
      let edgeDistance = CGFloat(abs(end - i)) * step
      let edgePull = id == 0 ? 0 : max(0, pull - 0.19) * max(0, 1 - edgeDistance / 62)
      let stress = 0.78 * pull + slope + edgePull
      let threshold = friction[i] + 0.29 / (1 + loose)
      // Static friction is higher than sliding friction. A small avalanche
      // continues into the next hollow, then locks until the next disturbance.
      guard stress > threshold * (flowing[i] ? 0.76 : 1) else {
        flowing[i] = false
        continue
      }
      let excess = stress - threshold * 0.76
      let speed = min(52, 4 + 75 * excess)
      let depth = min(loose, min(5.5, 0.65 * loose + 0.3))
      let transfer = min(loose, depth * speed * dt / step)
      if lip {
        // Accumulate *intent* until a few points of powder can fall together.
        // Debit the bank only when the matching particle is emitted.
        spill = min(loose, spill + transfer)
        guard spill * step >= 2.4 else { continue }
        let amount = min(spill, (4.5 + 6 * edgePull) / step)
        let sign = CGFloat(direction)
        let x = direction > 0 ? edge.maxX : edge.minX
        let point = CGPoint(x: x + sign * .random(in: 0...2), y: edge.minY + heights[i] - amount)
        guard let grain = scene.spawnGrain(at: point, area: amount * step, source: id)
        else { continue }
        heights[i] -= amount
        spill -= amount
        grain.vx = sign * (speed * 0.51 + .random(in: 1...28))
        grain.vy = .random(in: -16...14) - 48 * edgePull
      } else {
        // Keep the banks below the menu strip and never overshoot repose.
        let amount = min(transfer, excess * step * 0.49, 15 - heights[j])
        guard amount > 0.0005 else { continue }
        heights[i] -= amount
        heights[j] += amount
      }
      flowing[i] = true
      moved = true
    }
    if moved { dirty = true }
    return moved
  }

  func stopSlide() {
    guard slideDirection != 0 else { return }
    for i in flowing.indices { flowing[i] = false }
    spill = 0
    slideDirection = 0
  }
}
