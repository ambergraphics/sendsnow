import Cocoa
import QuartzCore
import SpriteKit

// The compositor advances these finite paths without an app display link,
// window enumeration or sensor callbacks. Only intensity changes touch the layer tree.
final class AmbientSnow {
  private let window: NSWindow
  let displayID: CGDirectDisplayID?
  private let sky = CALayer()
  var particleCount: Int { sky.sublayers?.count ?? 0 }
  var isAbove: Bool { window.level == .floating }
  var visible: Bool { window.isVisible }
  var animated: Bool { sky.sublayers?.first?.animation(forKey: "drift") != nil }
  private let companion = MapleLayer()
  private var petName = ""
  private var hover = MapleHover()
  var mapleAnchorWindow: NSWindow { window }
  var mapleFacingLeft: Bool { companion.affineTransform().a < 0 }
  var mapleScreenPoint: CGPoint? {
    guard visible, !petName.isEmpty, window.occlusionState.contains(.visible) else { return nil }
    let p = companion.visiblePosition
    return CGPoint(x: window.frame.minX + p.x, y: window.frame.minY + p.y)
  }

  func trackMaple(_ screenPoint: CGPoint) {
    guard let foot = mapleScreenPoint else { return }
    let p = CGPoint(x: (screenPoint.x - foot.x) * companion.affineTransform().a,
                    y: screenPoint.y - foot.y)
    if hover.entered(p) { companion.stroke() }
    guard window.frame.width >= 300 else { return }
    companion.considerWandering(within: 96...(window.frame.width - 96))
  }

  func pauseMapleWander() { companion.pauseWander() }

  func pickUpMaple() -> CGPoint? {
    guard mapleScreenPoint != nil else { return nil }
    let point = companion.pickUp()
    return CGPoint(x: window.frame.minX + point.x, y: window.frame.minY + point.y)
  }

  func carryMaple(to point: CGPoint) {
    companion.carry(to: CGPoint(x: point.x - window.frame.minX, y: point.y - window.frame.minY))
  }

  func putDownMaple() { companion.putDown() }

  func pet() {
    if visible && !petName.isEmpty { companion.pet() }
  }

  func setPet(_ name: String) {
    guard name != petName else { return }
    hover = MapleHover()
    petName = name
    companion.isHidden = name.isEmpty
    companion.setActive(visible && !name.isEmpty)
  }
  func play() {
    if visible && !petName.isEmpty { companion.celebrate() }
  }
  func feed() {
    if visible && !petName.isEmpty { companion.feed() }
  }
  private var lastWind: Double?
  private var slow = false
  private static let dot: CGImage? = {
    let image = NSImage(size: NSSize(width: 24, height: 24), flipped: false) { rect in
      NSGradient(colors: [.white, .white, NSColor.white.withAlphaComponent(0)])?
        .draw(in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
      return true
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
  }()

  init(_ screen: NSScreen) {
    displayID = screen.snowDisplayID
    window = NSWindow(
      contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: true)
    window.setFrame(screen.frame, display: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.ignoresMouseEvents = true
    window.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]
    let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
    sky.masksToBounds = true
    let root = CALayer()
    root.frame = view.bounds
    sky.frame = view.bounds
    root.addSublayer(sky)
    // Keep the paws flush with the screen in the drift-free compositor.
    companion.anchorPoint = CGPoint(x: 0.5, y: MapleLayer.footprint.y / companion.bounds.height)
    companion.position = CGPoint(x: 110, y: -1.5)
    companion.isHidden = true
    root.addSublayer(companion)
    view.layer = root
    view.wantsLayer = true
    window.contentView = view
  }
  func move(to frame: CGRect) {
    let sizeChanged = window.frame.size != frame.size
    window.setFrame(frame, display: false)
    guard sizeChanged else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let bounds = CGRect(origin: .zero, size: frame.size)
    window.contentView?.layer?.frame = bounds
    sky.frame = bounds
    sky.sublayers = nil
    CATransaction.commit()
  }
  func stop() {
    if window.isVisible {
      hover = MapleHover()
      companion.setActive(false)
      window.orderOut(nil)
    }
    if sky.sublayers != nil { sky.sublayers = nil }
  }
  func set(rate: Double, above: Bool, reduced: Bool, wind: Double) {
    guard rate > 0 || !petName.isEmpty else {
      stop()
      return
    }
    let level: NSWindow.Level =
      above ? .floating : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
    if window.level != level { window.level = level }
    if !window.isVisible {
      window.orderFrontRegardless()
      companion.setActive(!petName.isEmpty)
    }
    companion.setReduced(reduced)
    let w = window.frame.width
    let h = window.frame.height
    // Bound layer count independently of display pixel density.
    let count = max(rate > 0 ? 1 : 0, Int((rate * min(0.65, Double(w * h) / 3_000_000)).rounded()))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    if slow != reduced || wind != lastWind {
      sky.sublayers = nil
      slow = reduced
      lastWind = wind
    }
    let existing = sky.sublayers ?? []
    if existing.count > count {
      for layer in existing.dropFirst(count) { layer.removeFromSuperlayer() }
      return
    }
    let now = CACurrentMediaTime()
    for _ in existing.count..<count {
      let flake = CALayer()
      let z = Double.random(in: 0...1)
      let side = 2.4 + z * z * 5.6
      flake.contents = Self.dot
      flake.bounds = CGRect(x: 0, y: 0, width: side, height: side)
      flake.opacity = Float(0.35 + z * 0.58)
      let x = Double.random(in: 0...w)
      let t = (h + 20) / (slow ? 18 : (32 + 58 * z * z))
      let amplitude = slow ? 0 : Double.random(in: 10...42)
      let dx = slow ? 0 : min(0.55 * w, max(-0.55 * w, wind * t))
      let phase = Double.random(in: 0...6.28)
      let fall = CAKeyframeAnimation(keyPath: "position")
      fall.values = (0...20).map { i -> NSValue in
        let p = Double(i) / 20
        let sway = sin(phase + p * 13) * amplitude
        return NSValue(point: NSPoint(x: x + sway + dx * (p - 0.5), y: h + 10 - (h + 20) * p))
      }
      fall.duration = t
      fall.repeatCount = .infinity
      fall.beginTime = now - Double.random(in: 0..<t)
      fall.preferredFrameRateRange = CAFrameRateRange(minimum: 12, maximum: 24, preferred: 20)
      sky.addSublayer(flake)
      flake.add(fall, forKey: "drift")
    }
  }
}

extension Flurry {
  var isTest: Bool { CommandLine.arguments.contains("--test") }
  func isEditing(_ app: NSRunningApplication?) -> Bool {
    app?.bundleIdentifier?.lowercased() == "com.figma.desktop"
      || app?.localizedName == "Figma"
  }
  var simple: Bool {
    !home.overApps || !home.piles
  }
  func adjustIntensity() {
    // Slider motion need not change window ordering, sensor state or the menu.
    let ambient = simple && !paused && !sleepingNow
    for (i, (window, _, scene)) in overlays.enumerated() {
      scene.intensityPercent = home.intensityPercent
      if ambient && !window.isVisible && weather.density == nil {
        skies[i].set(
          rate: Snow.flakeRate(percent: home.intensityPercent),
          above: home.overApps, reduced: scene.reduced, wind: weather.wind)
      }
    }
  }

  func updateSnow(editing: Bool? = nil) {
    let ambient = simple
    // App activation changes the rendering budget on live scenes.
    let light = home.economy || (editing ?? (!isTest && isEditing(NSWorkspace.shared.frontmostApplication)))
    let suspend = paused || sleepingNow
    let interactive = !suspend && !ambient
    let showGift = !suspend && giftEnd > Date()
    let sense = interactive && !reduced && prefs.bool(forKey: "motion")
    if sense { sensors.start() } else { sensors.stop() }
    let rate =
      weather.density.map { $0 < 0 ? 0.0 : [48.0, 112, 230][$0] }
      ?? Snow.flakeRate(percent: home.intensityPercent)
    for (i, (window, view, s)) in overlays.enumerated() {
      s.lightOverlay = light
      s.intensityPercent = home.intensityPercent
      s.piles = interactive && home.piles
      s.reduced = reduced
      let id = skies[i].displayID
      s.sensors = sense && id.map({ CGDisplayIsBuiltin($0) != 0 }) == true ? sensors : nil
      if !sense { s.gravity.angle = nil }
      let delivery = showGift && s.childNode(withName: "incomingGift") != nil
      if ambient && !suspend && !delivery {
        skies[i].set(rate: rate, above: home.overApps, reduced: reduced, wind: weather.wind)
      } else {
        skies[i].stop()
      }
      let visible = interactive || delivery
      if visible && !window.isVisible {
        s.previous = nil
        s.nextScan = 0
        if view.scene == nil { view.presentScene(s) }
        view.isPaused = false
        window.orderFrontRegardless()
      } else if !visible {
        if window.isVisible { window.orderOut(nil) }
        if ambient && view.scene != nil { view.presentScene(nil) }
        if !view.isPaused { view.isPaused = true }
      }
      if (!interactive || !home.piles) && s.scoopPanel?.isVisible == true {
        s.scoopPanel?.orderOut(nil)
      }
      let panel = grips[i]
      let ball = s.ball
      ball.visible = interactive && showBall
      if ball.visible && !s.fullscreen {
        panel.ignoresMouseEvents = ball.phase != .ready
        if !panel.isVisible { panel.orderFrontRegardless() }
      } else {
        // The corner launcher is optional. Turning it off shouldn't cancel a
        // ball being packed in a drift or one that's already in flight.
        if !interactive || ball.holder === ball.grip {
          if ball.phase != .ready || !ball.body.isHidden { ball.reset() }
        }
        if panel.isVisible { panel.orderOut(nil) }
      }
    }
    refreshMapleMenuTracking()
  }
  // A transient delivery wakes the scene just for the duration of the animation.
  func deliver(_ name: String, _ text: String, _ pet: String, preview: Bool = false) {
    guard home.overApps || preview else { return }
    guard !overlays.isEmpty else { return }
    let pointer = NSEvent.mouseLocation
    let primaryDisplay = CGMainDisplayID()
    let index = overlays.firstIndex(where: { $0.0.frame.contains(pointer) })
      ?? skies.firstIndex(where: { $0.displayID == primaryDisplay }) ?? 0
    let scene = overlays[index].2
    let giftPet = skies[index].displayID == primaryDisplay ? pet : ""
    scene.receiveGift(from: name, note: text, pet: giftPet)
    if simple {
      giftEnd = Date().addingTimeInterval(13)
      updateSnow()
      DispatchQueue.main.asyncAfter(deadline: .now() + 13.1) { [weak self] in self?.updateSnow() }
    }
  }
}
