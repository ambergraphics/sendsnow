import Cocoa

// All displays share a single pending request. Never wait for WindowServer inside a frame.
final class WindowSnapshot {
  static let shared = WindowSnapshot()
  private let worker = DispatchQueue(label: "SendSnow.window-geometry", qos: .userInitiated)
  private var pending = false
  private var nextRequest = 0.0
  private var generation = 0
  private var lastPresenceCheck = 0.0
  private(set) var version = 0
  private(set) var geometry = 0
  private(set) var sampledAt = 0.0
  private(set) var movingUntil = 0.0
  private(set) var rows = [Surface]()
  private(set) var presentWindowIDs = Set<CGWindowID>()
  private let scenes = NSHashTable<Snow>.weakObjects()
  private var externalDragMonitor: Any?
  private var externalDragTimer: DispatchSourceTimer?
  private var externalDragEnabled = false
  private var probeUntil = 0.0
  private var releaseUntil = 0.0
  private var tracksExternalPress = false
  private var titlePress = false
  private var externalWindow: CGWindowID?
  private var lastFullSample = 0.0
  var tracksWindowDisappearance = false
  private var knownVisible = [CGWindowID: Int]()
  private var missing = [CGWindowID: (pid: Int, since: Double)]()
  private var visibilityCheckScheduled = false
  private var preserveUntil = 0.0
  private var minimizing = [CGWindowID: Double]()

  func register(_ scene: Snow) {
    scenes.add(scene)
  }

  func startExternalDragMonitoring() {
    guard !externalDragEnabled else { return }
    externalDragEnabled = true
    externalDragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) {
      [weak self] event in
      self?.observeExternalMouse(event.type)
    }
  }

  func stopExternalDragMonitoring() {
    if let externalDragMonitor { NSEvent.removeMonitor(externalDragMonitor) }
    externalDragMonitor = nil
    externalDragEnabled = false
    stopExternalSampling()
  }

  private func observeExternalMouse(_ type: NSEvent.EventType) {
    let now = ProcessInfo.processInfo.systemUptime
    if type == .leftMouseUp {
      titlePress = false
      if tracksExternalPress && externalDragTimer != nil { releaseUntil = now + 0.06 }
      return
    }
    if type == .leftMouseDragged {
      if titlePress && externalDragTimer == nil { startExternalSampling(until: now + 0.26, pressed: true) }
      return
    }
    titlePress = false
    guard let top = NSScreen.screens.first?.frame.maxY else { return }
    let location = NSEvent.mouseLocation
    let point = CGPoint(x: location.x, y: top - location.y)
    guard let window = rows.first(where: { $0.layer == 0 && !$0.isDock && $0.frame.contains(point) }),
          point.y - window.frame.minY < 52,
          scenes.allObjects.contains(where: { $0.piles && $0.view?.isPaused == false }) else { return }
    titlePress = true
    externalWindow = window.id
    startExternalSampling(until: now + 0.26, pressed: true)
  }

  private func startExternalSampling(until deadline: Double, pressed: Bool) {
    probeUntil = deadline
    releaseUntil = 0
    tracksExternalPress = pressed
    guard externalDragTimer == nil else { return }
    nextRequest = 0
    let timer = DispatchSource.makeTimerSource(queue: .main)
    timer.schedule(deadline: .now(), repeating: .milliseconds(13), leeway: .milliseconds(1))
    timer.setEventHandler { [weak self] in self?.sampleExternalDrag() }
    externalDragTimer = timer
    timer.resume()
  }

  private func stopExternalSampling() {
    externalDragTimer?.cancel()
    externalDragTimer = nil
    if !titlePress { externalWindow = nil }
    nextRequest = 0
  }

  private func sampleExternalDrag() {
    let now = ProcessInfo.processInfo.systemUptime
    if tracksExternalPress && releaseUntil == 0 && NSEvent.pressedMouseButtons & 1 == 0 {
      titlePress = false
      releaseUntil = now + 0.06
    }
    if releaseUntil > 0 ? now >= releaseUntil : now >= max(probeUntil, movingUntil) {
      stopExternalSampling()
      return
    }
    // Sample on its own clock instead of quantizing Quartz reads to SKView
    // callbacks. The worker still allows only one read in flight.
    request(interval: 0.012)
  }

  // A single geometry transaction updates both sides of a display seam.
  // SpriteKit callbacks on the two displays can run at different rates.
  func synchronize(at time: Double = ProcessInfo.processInfo.systemUptime) {
    let active = scenes.allObjects.filter { $0.view?.isPaused == false }
    guard !active.isEmpty else { return }
    let now = ProcessInfo.processInfo.systemUptime
    for scene in active { scene.applyWindowGeometry(self, at: time, now: now) }
    if active.count > 1 {
      for scene in active { scene.extras.transferAnchoredFigures(from: scene, among: active) }
    }
  }

  // Only metadata from Quartz Window Services. Preserve front-to-back order
  // for occlusion, without inspecting titles, pixels or the owning app's UI.
  static func read() -> [Surface]? {
    readFull()?.rows
  }

  private static func readFull() -> (rows: [Surface], visible: Set<CGWindowID>)? {
    guard let info = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
    ) as? [[String: Any]] else { return nil }
    let rows = surfaces(in: info, ownPID: Int(ProcessInfo.processInfo.processIdentifier))
    let visible = Set(info.compactMap { row -> CGWindowID? in
      guard row[kCGWindowIsOnscreen as String] as? Bool != false else { return nil }
      return row[kCGWindowNumber as String] as? CGWindowID
    })
    return (rows, visible)
  }

  private static func readWindow(_ id: CGWindowID) -> Surface? {
    guard let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]]
    else { return nil }
    return surfaces(in: info, ownPID: Int(ProcessInfo.processInfo.processIdentifier))
      .first { $0.id == id && $0.layer == 0 && !$0.isDock }
  }

  static func surfaces(in info: [[String: Any]], ownPID: Int) -> [Surface] {
    var seen = Set<CGWindowID>()
    return info.compactMap { row -> Surface? in
      guard row[kCGWindowIsOnscreen as String] as? Bool != false,
        let layer = row[kCGWindowLayer as String] as? Int, layer >= 0, layer < 24,
        let pid = row[kCGWindowOwnerPID as String] as? Int, layer == 0 || pid != ownPID,
        let alpha = row[kCGWindowAlpha as String] as? Double, alpha >= 0.995,
        let id = row[kCGWindowNumber as String] as? CGWindowID, id != kCGNullWindowID,
        let dict = row[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: dict),
        rect.minX.isFinite, rect.minY.isFinite, rect.maxX.isFinite, rect.maxY.isFinite,
        rect.width > 60, rect.height > 32,
        seen.insert(id).inserted
      else { return nil }
      return Surface(id: id, frame: rect, pid: pid, layer: layer,
        isDock: row[kCGWindowOwnerName as String] as? String == "Dock")
    }
  }

  static func allWindowIDs() -> Set<CGWindowID>? {
    guard let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] else { return nil }
    return Set(info.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
  }

  func invalidate() {
    generation += 1
    nextRequest = 0
    lastPresenceCheck = 0
    movingUntil = 0
    request()
  }

  func preserveAcrossSpaceChange() {
    preserveUntil = ProcessInfo.processInfo.systemUptime + 0.35
    knownVisible.removeAll()
    missing.removeAll()
    minimizing.removeAll()
  }

  static func isCollapsingTowardDock(from old: CGRect, to new: CGRect) -> Bool {
    // Both vertical edges travel down while the frame collapses. A move
    // keeps the width, and a normal resize leaves one vertical edge fixed.
    old.width - new.width >= max(18, old.width * 0.035)
      && new.minY - old.minY >= 12 && new.maxY - old.maxY >= 12
  }

  func applicationHidden(_ pid: pid_t) {
    let ids = Set(knownVisible.lazy.filter { $0.value == Int(pid) }.map(\.key))
      .union(missing.lazy.filter { $0.value.pid == Int(pid) }.map(\.key))
    releaseWindows(ids)
    request()
  }

  private func releaseWindows(_ ids: Set<CGWindowID>) {
    guard !ids.isEmpty else { return }
    for id in ids {
      knownVisible.removeValue(forKey: id)
      missing.removeValue(forKey: id)
    }
    for scene in scenes.allObjects where scene.view?.isPaused == false {
      for id in ids { scene.dismissWindow(id, includeRecentRoof: true) }
    }
  }

  private func observeVisibility(_ visible: Set<CGWindowID>, at time: Double,
                                 confirmedPresent: Set<CGWindowID>?) {
    let previous = knownVisible
    knownVisible = Dictionary(uniqueKeysWithValues:
      rows.lazy.filter { $0.layer == 0 && !$0.isDock }.map { ($0.id, $0.pid) })
    guard time >= preserveUntil else { return }
    // Quartz can keep the ID on screen as a fading or small animation
    // surface after its ordinary roof has disappeared. Only debounce that
    // ambiguous case. An ID gone from the on-screen list has lost support.
    for (id, pid) in previous where knownVisible[id] == nil {
      missing[id] = (pid, time)
    }
    missing = missing.filter { knownVisible[$0.key] == nil }
    let confirmed = Set(missing.compactMap { id, entry in
      !visible.contains(id) || confirmedPresent?.contains(id) == false
        || time - entry.since >= 0.055 ? id : nil
    })
    releaseWindows(confirmed)
    if !missing.isEmpty && !visibilityCheckScheduled {
      visibilityCheckScheduled = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.062) {
        self.visibilityCheckScheduled = false
        if !self.missing.isEmpty { self.request() }
      }
    }
  }

  func request() {
    guard externalDragTimer == nil else { return }
    request(interval: 1.0 / 30)
  }

  private func request(interval: Double) {
    let now = ProcessInfo.processInfo.systemUptime
    guard !pending, now + 0.002 >= nextRequest else { return }
    pending = true
    nextRequest = now + interval
    let generation = self.generation
    let previousRows = rows
    let lastKnown = presentWindowIDs
    let mayRefreshPresence = now - lastPresenceCheck >= 0.55
    let focus = externalDragTimer != nil && now - lastFullSample < 0.072 ? externalWindow : nil
    worker.async {
      let began = ProcessInfo.processInfo.systemUptime
      let filtered: [Surface]?
      let rawVisible: Set<CGWindowID>?
      let full: Bool
      if let focus, let current = Self.readWindow(focus), previousRows.contains(where: { $0.id == focus }) {
        filtered = previousRows.map { $0.id == focus ? current : $0 }
        rawVisible = nil
        full = false
      } else {
        let captured = Self.readFull()
        filtered = captured?.rows
        rawVisible = captured?.visible
        full = true
      }
      let sampleTime = (began + ProcessInfo.processInfo.systemUptime) * 0.5
      let snapshot = filtered.map { rows in
        let frames = Dictionary(uniqueKeysWithValues: previousRows.lazy
          .filter { $0.layer == 0 && !$0.isDock }
          .map { ($0.id, $0.frame) })
        let changed = rows.first { row in
          frames[row.id].map { $0 != row.frame } ?? false
        }?.id
        let visible = Set(rows.lazy.filter { $0.layer == 0 && !$0.isDock }.map(\.id))
        let missing = lastKnown.subtracting(visible)
        let refresh = full && !missing.isEmpty && mayRefreshPresence
        let stillPresent = refresh ? Self.allWindowIDs().map { missing.intersection($0) } : nil
        return (rows, changed, visible.union(stillPresent ?? missing), refresh,
                stillPresent.map { visible.union($0) })
      }
      DispatchQueue.main.async {
        self.pending = false
        guard generation == self.generation else {
          self.request()
          return
        }
        guard let (capturedRows, changed, present, checkedPresence, confirmed) = snapshot else { return }
        if full { self.lastFullSample = sampleTime }
        if self.tracksWindowDisappearance && sampleTime >= self.preserveUntil {
          self.minimizing = self.minimizing.filter { id, deadline in
            sampleTime < deadline && rawVisible?.contains(id) != false
          }
          if NSEvent.pressedMouseButtons & 1 == 0 {
            let previousFrames = Dictionary(uniqueKeysWithValues:
              previousRows.lazy.filter { $0.layer == 0 && !$0.isDock }.map { ($0.id, $0.frame) })
            var collapsing = Set<CGWindowID>()
            for row in capturedRows where row.layer == 0 && !row.isDock && self.minimizing[row.id] == nil {
              guard let old = previousFrames[row.id],
                    Self.isCollapsingTowardDock(from: old, to: row.frame) else { continue }
              // Keep the animation out of the collision geometry without
              // permanently excluding a window that remains on screen.
              self.minimizing[row.id] = sampleTime + 0.65
              collapsing.insert(row.id)
            }
            self.releaseWindows(collapsing)
          }
        }
        let rows = self.minimizing.isEmpty ? capturedRows : capturedRows.filter {
          self.minimizing[$0.id] == nil
        }
        if rows != self.rows || present != self.presentWindowIDs {
          self.rows = rows
          self.presentWindowIDs = present
          self.geometry += 1
        }
        self.sampledAt = sampleTime
        if let changed {
          self.movingUntil = sampleTime + 0.22
          if self.externalDragEnabled && self.externalDragTimer == nil {
            self.externalWindow = changed
            self.startExternalSampling(until: self.movingUntil,
                                       pressed: NSEvent.pressedMouseButtons & 1 != 0)
          }
        }
        if checkedPresence { self.lastPresenceCheck = sampleTime }
        if self.tracksWindowDisappearance, let rawVisible {
          self.observeVisibility(rawVisible, at: sampleTime, confirmedPresent: confirmed)
        }
        self.version += 1
        self.synchronize()
      }
    }
  }
}

extension Snow {
  // Explicit actions (build a snowman) and the deterministic geometry checks need fresh data.
  func scan(at time: Double) {
    if let rows = WindowSnapshot.read() {
      scan(at: time, info: rows.filter { !dismissedWindowIDs.contains($0.id) },
           presentWindowIDs: WindowSnapshot.allWindowIDs())
      // Discard any older asynchronous result still in flight.
      WindowSnapshot.shared.invalidate()
    }
    seenSnapshot = WindowSnapshot.shared.version
    seenGeometry = -1
    scannedPiles = piles
  }

  func applyWindowGeometry(_ snapshot: WindowSnapshot, at time: Double, now: Double) {
    let overrides = windowFrameOverrides?() ?? [:]
    let localChange = overrides != previousFrameOverrides
    // Two coalesced AppKit moves can arrive inside one refresh interval.
    // Clamp their velocity denominator instead of dropping the motion sample.
    let localInterval = max(1.0 / 120, time - windowOverridesObservedAt)
    if !overrides.isEmpty { windowOverridesObservedAt = time }
    if seenSnapshot != snapshot.version || scannedPiles != piles || localChange {
      let freshGeometry = seenGeometry != snapshot.geometry
      let freshSample = seenSnapshot != snapshot.version
      seenSnapshot = snapshot.version
      if freshSample && !dismissedWindowIDs.isEmpty {
        dismissedWindowIDs.formIntersection(snapshot.rows.lazy.map(\.id))
      }
      let sampleTime = freshSample ? max(lastScan, time - max(0, now - snapshot.sampledAt)) : time
      if freshGeometry || scannedPiles != piles || localChange
        || (freshSample && !seamSupportedRoofs.isEmpty)
        || velocities.values.contains(where: { $0.dx != 0 || $0.dy != 0 }) {
        // Keep Quartz visibility and stacking. The host can supply a newer
        // frame for windows it owns while a title-bar drag is in progress.
        let visible = dismissedWindowIDs.isEmpty ? snapshot.rows : snapshot.rows.filter {
          !dismissedWindowIDs.contains($0.id)
        }
        let rows = overrides.isEmpty ? visible : visible.map { row in
          guard let frame = overrides[row.id] else { return row }
          return Surface(id: row.id, frame: frame, pid: row.pid, layer: row.layer, isDock: row.isDock)
        }
        let localTiming = localChange ? (Set(overrides.keys), localInterval) : nil
        scan(at: localChange ? time : sampleTime, info: rows,
             presentWindowIDs: snapshot.presentWindowIDs, localTiming: localTiming)
        seenGeometry = snapshot.geometry
        scannedPiles = piles
        previousFrameOverrides = overrides
      } else {
        lastScan = sampleTime
      }
    }
  }

  func updateWindows(at time: Double, dragging: Bool) {
    let snapshot = WindowSnapshot.shared
    let now = ProcessInfo.processInfo.systemUptime
    if seenSnapshot != snapshot.version || scannedPiles != piles {
      if view == nil { applyWindowGeometry(snapshot, at: time, now: now) }
      else { snapshot.synchronize(at: time) }
    }
    let pressed = dragging && piles && ball.phase != .held
    if pressed && !wasPressed { draggingSince = time }
    let moving = now < snapshot.movingUntil && piles && !fullscreen
    if time >= nextScan || pressed != wasPressed || moving {
      // Display callbacks are quantized to native refresh intervals. A second
      // 15 Hz limit here can skip every other callback on a 75 Hz display.
      // Keep geometry under the shared 30 Hz cap and throttle animation in Snow.
      snapshot.request()
      // Briefly probe at display cadence when a drag begins. Once confirmed,
      // track continuously until it stops, even for keyboard-driven moves.
      // An ordinary canvas gesture returns to the slower probe interval.
      let interval: Double
      if fullscreen || !piles {
        interval = 0.6
      } else if pressed && time - draggingSince < 0.26 {
        interval = quiet ? 1.0 / 15 : 1.0 / 30
      } else if pressed {
        interval = quiet ? 0.16 : 0.12
      } else if snapshot.tracksWindowDisappearance {
        interval = quiet ? 0.15 : 0.12
      } else {
        interval = quiet ? 0.31 : 0.25
      }
      nextScan = time + interval - 0.002
    }
    wasPressed = pressed
  }
}
