import Cocoa
import SpriteKit

struct Surface: Equatable {
  let id: CGWindowID
  let frame: CGRect
  var pid: Int = 0
  var layer: Int = 0
  var isDock = false
}

extension NSScreen {
  var snowDisplayID: CGDirectDisplayID? {
    (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
  }
}

// Display coordinates are in points in both APIs. The AppKit origin is at the
// lower left of the display; Quartz places the origin at its upper left.
struct SnowScreenGeometry: Equatable {
  let frame: CGRect
  let quartzFrame: CGRect
  let ceiling: CGFloat
  let scale: CGFloat

  init(_ screen: NSScreen, displayID: CGDirectDisplayID) {
    frame = screen.frame
    quartzFrame = CGDisplayBounds(displayID)
    ceiling = min(screen.visibleFrame.maxY, frame.maxY - screen.safeAreaInsets.top) - frame.minY
    scale = screen.backingScaleFactor
  }

  func localFrame(_ rect: CGRect) -> CGRect {
    CGRect(x: rect.minX - quartzFrame.minX, y: frame.height + quartzFrame.minY - rect.maxY,
           width: rect.width, height: rect.height)
  }
}

struct BankSlices {
  let windowX: CGFloat
  let banks: [Bank]
  let savedAt: Double
  let awaitingDisappearanceCheck: Bool
}

struct BankHeightSample {
  let height: CGFloat
  let recordedAt: Double
}

struct WindowFall {
  struct Clump {
    let point: CGPoint
    let area: CGFloat
  }

  let source: CGWindowID
  var remaining: ArraySlice<Clump>
}

// Skip click-catching overlays and auxiliary panels when confirming which
// ordinary window is present at a screen point. A zero hit is desktop.
func seamRoofIsSupported(
  by id: CGWindowID, at point: CGPoint, ordinary: Set<CGWindowID>,
  remaining: inout Int, hitTest: (CGPoint, Int) -> Int
) -> Bool? {
  var below = 0
  while remaining > 0 {
    remaining -= 1
    let hit = hitTest(point, below)
    if hit == Int(id) { return true }
    guard let window = CGWindowID(exactly: hit), window != 0,
          hit != below, !ordinary.contains(window) else { return false }
    below = hit
  }
  return nil
}

extension Snow {
  // AppKit can report an owned window's dismissal before Quartz has removed
  // its last on-screen entry. Release the snow once, at the old roof.
  @discardableResult
  func dismissWindow(_ id: CGWindowID, includeRecentRoof: Bool = false) -> Bool {
    dismissedWindowIDs.insert(id)
    let count = flakes.count
    let figureReleased = extras.shakeWindows([id: .zero], in: self)
    let ballReleased = ball.dropFromWindow(id, in: self)
    let active = banks.filter { $0.id == id }
    let drop: [Bank]
    if active.isEmpty, includeRecentRoof, let recent = recentBankSlices[id],
       recent.awaitingDisappearanceCheck || lastScan - recent.savedAt < 0.8 {
      // Another surface can cover the roof just before macOS starts
      // minimizing it. Fall from the last visible roof once dismissal is known.
      drop = recent.banks
    } else {
      drop = active
    }
    for bank in drop {
      queueWindowFall(bank)
      bank.node.removeFromParent()
    }
    banks.removeAll { $0.id == id }
    recentBankSlices.removeValue(forKey: id)
    seamSupportedRoofs.removeValue(forKey: id)
    frames.removeValue(forKey: id)
    onScreenWindowIDs.remove(id)
    velocities.removeValue(forKey: id)
    lastWindowMovement.removeValue(forKey: id)
    nextWindowShake.removeValue(forKey: id)
    windowDust.removeValue(forKey: id)
    seenSnapshot = -1
    if !drop.isEmpty { releasePendingWindowFalls() }
    let released = flakes.count > count || figureReleased || ballReleased
    if released { presentFallingSnow(duration: figureReleased ? 0.65 : 0.24) }
    return released || (!drop.isEmpty && pendingWindowFalls.contains { $0.source == id })
  }

  private func queueWindowFall(_ bank: Bank) {
    guard piles, !reduced else { return }
    let target: CGFloat = 135
    var clumps = [WindowFall.Clump]()
    var area: CGFloat = 0
    var weightedX: CGFloat = 0
    var crest: CGFloat = 0
    var spanStart = 0
    for (sample, height) in bank.heights.enumerated() {
      let contribution = height * bank.step
      area += contribution
      weightedX += CGFloat(sample) * bank.step * contribution
      crest = max(crest, height)
      guard area >= target || sample == bank.heights.count - 1 || sample - spanStart >= 6 else { continue }
      spanStart = sample + 1
      guard area > 0 else { continue }
      let point = CGPoint(x: bank.edge.minX + weightedX / area,
                          y: max(bank.edge.minY, bank.edge.minY + crest * .random(in: 0.38...0.80) - 2))
      clumps.append(WindowFall.Clump(point: point, area: area))
      area = 0
      weightedX = 0
      crest = 0
    }
    guard !clumps.isEmpty else { return }
    // Let the first burst appear across the whole roof, including wide roofs
    // that need several turns under the particle budget.
    let distributed = (0..<3).flatMap { offset in
      stride(from: offset, to: clumps.count, by: 3).map { clumps[$0] }
    }
    pendingWindowFalls.append(WindowFall(source: bank.id, remaining: distributed[...]))
  }

  func releasePendingWindowFalls() {
    guard piles, !reduced else {
      pendingWindowFalls.removeAll()
      return
    }
    var released = false
    for _ in 0..<12 {
      guard remainingGrainBudget > 0, !pendingWindowFalls.isEmpty else { break }
      var fall = pendingWindowFalls.removeFirst()
      guard let packet = fall.remaining.popFirst(),
            let clump = spawnGrain(at: packet.point, area: packet.area, source: fall.source)
      else { break }
      let aspect = CGFloat.random(in: 1.45...2.6)
      clump.size = CGSize(width: 1.3 * sqrt(packet.area * aspect),
                          height: 1.3 * sqrt(packet.area / aspect))
      clump.isWindowFall = true
      clump.vx = .random(in: -42...42)
      clump.vy = -.random(in: 78...158)
      released = true
      if !fall.remaining.isEmpty { pendingWindowFalls.append(fall) }
    }
    if released { presentFallingSnow() }
  }

  func scan(
    at time: Double, info: [Surface], presentWindowIDs: Set<CGWindowID>? = nil,
    localTiming: (ids: Set<CGWindowID>, interval: Double)? = nil
  ) {
    let bounds = CGRect(origin: .zero, size: size)
    let primaryTop = screenGeometry.map { $0.frame.maxY + $0.quartzFrame.minY }
      ?? NSScreen.screens.first?.frame.maxY ?? size.height
    let ceiling = screenGeometry?.ceiling ?? size.height
    var dock: CGRect?
    let candidates = info.compactMap { row -> Surface? in
      let r = screenGeometry?.localFrame(row.frame)
        ?? CGRect(x: row.frame.minX - origin.x, y: primaryTop - row.frame.maxY - origin.y,
                  width: row.frame.width, height: row.frame.height)
      if row.isDock {
        if r.intersects(bounds), abs(r.minY) < 8 && r.height < 160 && r.width > 180 { dock = r }
        return nil
      }
      guard row.layer == 0 || (r.width < size.width && r.height < size.height * 0.86) else {
        return nil
      }
      return Surface(id: row.id, frame: r, pid: row.pid, layer: row.layer)
    }
    var (windows, popups) = splitSurfaces(candidates, in: bounds)
    popupRects = popups
    fullscreen = windows.first?.frame.contains(bounds.insetBy(dx: 1, dy: 1)) == true
    if let dock { windows.insert(Surface(id: UInt32.max, frame: dock), at: 0) }
    let onScreen = Set(info.map(\.id))
    reconcile(windows, at: time, ceiling: ceiling,
              presentWindowIDs: presentWindowIDs.map { onScreen.union($0) } ?? onScreen,
              onScreenWindowIDs: onScreen, localTiming: localTiming)
  }

  func reconcile(
    _ windows: [Surface], at time: Double, ceiling: CGFloat? = nil,
    presentWindowIDs: Set<CGWindowID>? = nil, onScreenWindowIDs: Set<CGWindowID>? = nil,
    localTiming: (ids: Set<CGWindowID>, interval: Double)? = nil
  ) {
    let dt = time - lastScan
    let samplingMotion = dt >= 1.0 / 120 && dt < 0.4
    let animate = piles && !reduced && samplingMotion
    lastScan = time
    var next = [Bank]()
    let groups = Dictionary(grouping: banks, by: { $0.id })
    if piles {
      let edge = CGRect(x: 0, y: 0, width: size.width, height: 1)
      if let floor = groups[0]?.first, floor.edge == edge {
        next.append(floor)
      } else {
        next.append(bank(on: edge, id: 0, from: groups[0] ?? [], shift: 0))
      }
    }
    var speeds = [CGWindowID: CGVector]()
    var translations = [CGWindowID: CGVector]()
    var shakes = [CGWindowID: CGVector]()
    var dusting = Set<CGWindowID>()
    let current = Dictionary(windows.map { ($0.id, $0.frame) }, uniquingKeysWith: { first, _ in first })
    lastWindowMovement = lastWindowMovement.filter { current[$0.key] != nil }
    windowDust = windowDust.filter { current[$0.key] != nil }
    let onScreen = onScreenWindowIDs ?? presentWindowIDs
    // Unknown disappearance can be a Space change or a minimize animation.
    // Only animate a delayed close while the scene's previous position is fresh.
    if animate, let presentWindowIDs {
      for (id, slices) in recentBankSlices where current[id] == nil
        && !presentWindowIDs.contains(id) && slices.awaitingDisappearanceCheck
        && time < slices.savedAt + 1
      {
        for b in slices.banks { queueWindowFall(b) }
      }
    }
    recentBankSlices = recentBankSlices.filter { id, slices in
      current[id] != nil || (presentWindowIDs?.contains(id) == true
        && (onScreen?.contains(id) != true || time < slices.savedAt + 1))
    }
    nextWindowShake = nextWindowShake.filter { current[$0.key] != nil && time < $0.value }
    for w in windows {
      guard let before = frames[w.id] else {
        speeds[w.id] = .zero
        continue
      }
      let dx = w.frame.minX - before.minX
      let dy = w.frame.maxY - before.maxY
      let travel = hypot(dx, dy)
      let sinceLastPosition = time - (lastWindowMovement[w.id] ?? -.infinity)
      let reportedInterval = travel > 0 && sinceLastPosition < 0.08 ? max(dt, sinceLastPosition) : dt
      let interval = localTiming.flatMap { $0.ids.contains(w.id) ? $0.interval : nil } ?? reportedInterval
      let motionSample = interval >= 1.0 / 120 && interval < 0.4
      translations[w.id] = CGVector(dx: dx, dy: dy)
      guard before.size == w.frame.size else {
        speeds[w.id] = .zero
        lastWindowMovement.removeValue(forKey: w.id)
        windowDust.removeValue(forKey: w.id)
        continue
      }
      if travel > 0 {
        lastWindowMovement[w.id] = time
        if motionSample {
          fastUntil = time + 0.18
          if w.id != UInt32.max { noteWindowGeometryMoved(at: time) }
        }
      }
      let previous = velocities[w.id] ?? .zero
      // One unchanged snapshot during a drag is often just a repeated
      // WindowServer position. Wait briefly before treating it as braking.
      if interval < 1.0 / 120 || (travel == 0 && time - (lastWindowMovement[w.id] ?? 0) < 0.028) {
        speeds[w.id] = previous
        continue
      }
      let velocity = motionSample ? CGVector(dx: dx / interval, dy: dy / interval) : .zero
      speeds[w.id] = velocity
      // Use both velocities so braking can release grains even when the new
      // frame barely moved. A fixed per-frame distance misses fast samples.
      guard piles, !reduced, motionSample, nextWindowShake[w.id] == nil,
        w.id != UInt32.max else { continue }
      let speed = max(abs(previous.dx), abs(previous.dy), abs(velocity.dx), abs(velocity.dy))
      let impulse = CGVector(dx: previous.dx - velocity.dx, dy: previous.dy - velocity.dy)
      let strength = hypot(impulse.dx, impulse.dy)
      let sharpChange = speed >= 340 && strength >= 240 && strength / interval >= 4400
      let fastCarry = max(abs(velocity.dx), abs(velocity.dy)) >= 520 && travel >= 5
      if sharpChange || fastCarry {
        shakes[w.id] = impulse
        nextWindowShake[w.id] = time + 0.24
        windowDust.removeValue(forKey: w.id)
      } else if travel > 0 {
        var dust = windowDust[w.id] ?? (0, 0)
        dust.distance = min(40, dust.distance + travel)
        if dust.distance >= 40 && time >= dust.nextRelease {
          dusting.insert(w.id)
          dust = (0, time + 0.22)
        }
        windowDust[w.id] = dust
      } else if time - (lastWindowMovement[w.id] ?? 0) > 0.18 {
        windowDust.removeValue(forKey: w.id)
      }
    }
    if extras.shakeWindows(shakes, in: self) { presentFallingSnow(duration: 0.48) }
    let visible = piles
      ? ledges(windows.map(\.frame), in: CGRect(origin: .zero, size: size), includeUpperEdge: smoothTopEdge)
      : []
    let top = ceiling ?? size.height
    let maxBankY = smoothTopEdge ? size.height : top - 16
    let currentDisplay = screenGeometry?.frame
    let otherDisplays = view == nil || currentDisplay == nil
      ? [] : NSScreen.screens.map(\.frame).filter { $0 != currentDisplay }
    let seamWindows = Set(visible.filter { _, edge in edge.minY <= maxBankY }.map { windows[$0.0] }
      .filter { window in
        let world = window.frame.offsetBy(dx: origin.x, dy: origin.y)
        return otherDisplays.contains { !world.intersection($0).isEmpty }
      }.map(\.id))
    seamSupportedRoofs = seamSupportedRoofs.filter { seamWindows.contains($0.key) }
    if !seamWindows.isEmpty {
      var candidates = [CGWindowID]()
      var spans = [CGWindowID: [CGRect]]()
      for (index, edge) in visible where edge.minY <= maxBankY && seamWindows.contains(windows[index].id) {
        let id = windows[index].id
        if spans[id] == nil { candidates.append(id) }
        spans[id, default: []].append(edge)
      }
      let ordinary = Set(windows.map(\.id)).subtracting([UInt32.max])
      var remaining = 8
      // Check the main part of a roof first. Rotate the first candidate
      // so multiple overlapping windows cannot starve the same slice.
      let start = seamProbeStart % candidates.count
      var checked = 0
      for i in 0..<candidates.count where remaining > 0 {
        let id = candidates[(start + i) % candidates.count]
        var supported: Bool?
        for edge in (spans[id] ?? []).sorted(by: { $0.width > $1.width }).prefix(2) where remaining > 0 {
          let point = CGPoint(x: origin.x + edge.midX, y: origin.y + edge.minY - 8.5)
          if let result = seamRoofIsSupported(by: id, at: point, ordinary: ordinary,
                                               remaining: &remaining,
                                               hitTest: NSWindow.windowNumber(at:belowWindowWithWindowNumber:)) {
            supported = result
            if result { break }
          }
        }
        if let supported { seamSupportedRoofs[id] = supported }
        checked += 1
      }
      seamProbeStart = (start + checked) % candidates.count
    }
    for (index, edge) in visible where edge.minY <= maxBankY {
      let w = windows[index]
      if seamWindows.contains(w.id), seamSupportedRoofs[w.id] != true { continue }
      let cutLeft = edge.minX == 0 && w.frame.minX + 12 < 0
      let cutRight = edge.maxX == size.width && w.frame.maxX - 12 > size.width
      let old = groups[w.id] ?? []
      let shift = translations[w.id] ?? .zero
      let b: Bank
      if let same = old.first(where: { bank in
        let translated = bank.edge.offsetBy(dx: shift.dx, dy: shift.dy)
        return abs(translated.minX - edge.minX) < 0.0001 && abs(translated.minY - edge.minY) < 0.0001
          && abs(translated.width - edge.width) < 0.0001
      }) {
        b = same
        if b.edge != edge {
          b.edge = edge
          b.node.position = edge.origin
        }
      } else {
        b = bank(on: edge, id: w.id, from: old, shift: shift.dx, windowX: w.frame.minX, at: time)
      }
      b.continuesLeft = cutLeft
      b.continuesRight = cutRight
      b.roundsRidgeEnds = smoothWindowCaps
      b.clipRidge(to: smoothTopEdge ? top - edge.minY : nil)
      if let impulse = shakes[w.id] {
        shed(b, fraction: 1, velocity: impulse,
             offset: CGVector(dx: -shift.dx, dy: -shift.dy), fallingSpeed: 80,
             depthLimit: 5.4, maxGrains: 18, spread: true)
      } else if dusting.remove(w.id) != nil {
        shed(b, fraction: 1, velocity: .zero,
             offset: CGVector(dx: -shift.dx, dy: -shift.dy), fallingSpeed: 40,
             depthLimit: 0.65, maxGrains: 2)
      }
      b.redraw()
      next.append(b)
    }
    let retained = Set(next.map(ObjectIdentifier.init))
    let replaced = banks.filter { !retained.contains(ObjectIdentifier($0)) }
    if piles {
      for id in current.keys where seamSupportedRoofs[id] != false
        && time >= (recentBankSlices[id]?.savedAt ?? time) + 1 {
        recentBankSlices.removeValue(forKey: id)
      }
      for (id, pieces) in Dictionary(grouping: replaced, by: \.id)
      where id != 0 && id != UInt32.max && (current[id] != nil || presentWindowIDs?.contains(id) == true) {
        guard let before = frames[id] else { continue }
        if recentBankSlices.count >= 96, recentBankSlices[id] == nil,
          let oldest = recentBankSlices.min(by: { $0.value.savedAt < $1.value.savedAt })?.key {
          recentBankSlices.removeValue(forKey: oldest)
        }
        recentBankSlices[id] = BankSlices(
          windowX: before.minX, banks: pieces, savedAt: time,
          awaitingDisappearanceCheck: current[id] == nil && onScreen?.contains(id) != true
        )
      }
    } else {
      recentBankSlices.removeAll()
    }
    for b in replaced {
      if b.id != 0 && b.id != UInt32.max && current[b.id] == nil
        && onScreen?.contains(b.id) == true {
        noteWindowGeometryMoved(at: time)
      }
      if animate && b.id != 0 && b.id != UInt32.max && current[b.id] == nil
        && presentWindowIDs?.contains(b.id) != true
      {
        queueWindowFall(b)
      }
      b.node.removeFromParent()
    }
    for b in next where b.node.parent == nil { addChild(b.node) }
    ball.updateWindowSupport(from: frames, to: current, banks: next, in: self)
    banks = next
    frames = current
    self.onScreenWindowIDs = onScreen ?? Set(current.keys)
    velocities = speeds
    extras.positionAnchoredFigures(in: self)
    if !pendingWindowFalls.isEmpty { releasePendingWindowFalls() }
  }

  func localBankSample(for id: CGWindowID, windowX x: CGFloat, at time: Double) -> BankHeightSample? {
    if let frame = frames[id] {
      let sampleX = x + frame.minX
      if let b = banks.first(where: { $0.id == id && sampleX >= $0.edge.minX && sampleX <= $0.edge.maxX }) {
        return BankHeightSample(height: b.surface(sampleX - b.edge.minX), recordedAt: lastScan)
      }
    }
    guard let slices = recentBankSlices[id], time < slices.savedAt + 1 else { return nil }
    return bankSample(in: slices, windowX: x)
  }

  func localBankHeight(for id: CGWindowID, windowX x: CGFloat, at time: Double) -> CGFloat? {
    localBankSample(for: id, windowX: x, at: time)?.height
  }

  private func bankSample(in slices: BankSlices, windowX x: CGFloat) -> BankHeightSample? {
    guard let height = bankHeight(in: slices, windowX: x) else { return nil }
    return BankHeightSample(height: height, recordedAt: slices.savedAt)
  }

  private func bankHeight(in slices: BankSlices, windowX x: CGFloat) -> CGFloat? {
    let sampleX = slices.windowX + x
    return slices.banks.first(where: { sampleX >= $0.edge.minX && sampleX <= $0.edge.maxX })
      .map { $0.surface(sampleX - $0.edge.minX) }
  }

  private func bank(
    on edge: CGRect, id: CGWindowID, from old: [Bank], shift: CGFloat,
    windowX: CGFloat? = nil, at time: Double = 0
  ) -> Bank {
    let bank = Bank(edge, id: id)
    guard !old.isEmpty || windowX != nil else { return bank }
    // Transfer overlapping snow when a ledge is clipped, split or resized.
    for i in bank.heights.indices {
      let x = edge.minX + CGFloat(i) * bank.step
      let formerX = x - shift
      if let source = old.first(where: { formerX >= $0.edge.minX && formerX <= $0.edge.maxX }) {
        bank.heights[i] = id == 0 ? source.heights[source.index(formerX)]
          : source.surface(formerX - source.edge.minX)
      } else if let windowX {
        let relativeX = x - windowX
        let archived = recentBankSlices[id].flatMap { bankSample(in: $0, windowX: relativeX) }
        let neighbor = neighboringBankSample?(id, relativeX, time)
        if let neighbor, neighbor.recordedAt > (archived?.recordedAt ?? -.infinity) {
          bank.heights[i] = neighbor.height
        } else if let archived {
          bank.heights[i] = archived.height
        }
      }
    }
    bank.dirty = true
    return bank
  }
}
