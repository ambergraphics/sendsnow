import AppKit

// Optional measurement of one real external window. The independent
// WindowServer reference reads the ID only, never titles or window contents.
final class FinderTrace {
  let baseline: Bool
  private let window: CGWindowID
  private let displayTop: CGFloat
  private let reference: DispatchSourceTimer
  private let seedCap: Bool
  private var seededDisplays = Set<CGDirectDisplayID>()

  init?() {
    let variables = ProcessInfo.processInfo.environment
    guard let raw = variables["SNOW_LAB_TRACE_WINDOW"], let id = CGWindowID(raw),
          let top = NSScreen.screens.first?.frame.maxY else { return nil }
    window = id
    displayTop = top
    baseline = variables["SNOW_LAB_TRACE_BASELINE"] == "1"
    seedCap = variables["SNOW_LAB_TRACE_SEED_CAP"] == "1"
    reference = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "SnowLab.reference"))
    reference.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
    reference.setEventHandler {
      let before = ProcessInfo.processInfo.systemUptime
      guard let rows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
            let bounds = rows.first?[kCGWindowBounds as String] as? NSDictionary,
            let frame = CGRect(dictionaryRepresentation: bounds) else { return }
      let now = ProcessInfo.processInfo.systemUptime
      let row = rows.first
      let visible = row?[kCGWindowIsOnscreen as String] as? Bool ?? false
      let alpha = row?[kCGWindowAlpha as String] as? Double ?? 0
      print("window,\((before + now) / 2),\(frame.minX),\(frame.minY),\(frame.width),\(frame.height),\(visible),\(alpha)")
    }
    reference.resume()
  }

  deinit { reference.cancel() }

  func record(_ scene: Snow, display: CGDirectDisplayID) {
    let time = ProcessInfo.processInfo.systemUptime
    let bank = scene.banks.first { $0.id == window }
    if seedCap, let bank, seededDisplays.insert(display).inserted {
      bank.heights = bank.peaks.map { $0 * 0.75 }
      bank.dirty = true
      print("seed,\(time),\(display),\(bank.heights.reduce(0, +) * bank.step)")
    }
    let roof = bank.map { displayTop - scene.origin.y - $0.node.position.y } ?? .nan
    let left = bank.map { scene.origin.x + $0.node.position.x } ?? .nan
    let x = scene.frames[window].map { scene.origin.x + $0.minX } ?? .nan
    let moving = time < WindowSnapshot.shared.movingUntil
    print("roof,\(time),\(display),\(x),\(roof),\(left),\(scene.view?.preferredFramesPerSecond ?? 0),\(moving)")
    let falling = scene.flakes.filter { $0.source == window && $0.isWindowFall }
    if let highest = falling.max(by: { $0.position.y < $1.position.y }) {
      let y = displayTop - scene.origin.y - highest.position.y
      print("fall,\(time),\(display),\(falling.count),\(y)")
    }
  }
}
