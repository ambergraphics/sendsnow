import AppKit
import QuartzCore
import SwiftUI

/// The compositor advances these finite paths without a display link or a timer.
final class MapleLayer: CALayer {
  static let footprint = CGPoint(x: 90, y: 7)
  private var pieces: [MaplePart: CALayer] = [:]
  private var active = false
  private var reduced = false
  private var wander = MapleWander()
  private var poseUntil: TimeInterval = 0
  private var held = false
  private var carried = false
  private static let floorY: CGFloat = -1.5


  var visiblePosition: CGPoint { (presentation() ?? self).position }

  override init() {
    super.init()
    reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    bounds = CGRect(x: 0, y: 0, width: 180, height: 96)
    for part in MaplePart.allCases {
      guard let image = part.image else { continue }
      let piece = CALayer()
      piece.name = part.rawValue
      piece.contents = image
      piece.bounds = CGRect(origin: .zero, size: part.size(for: image))
      piece.anchorPoint = part.anchor
      piece.position = Self.footprint
      piece.opacity = Float(part.restingOpacity)
      pieces[part] = piece
      addSublayer(piece)
    }
  }

  override init(layer: Any) { super.init(layer: layer) }
  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  func pickUp() -> CGPoint {
    pauseWander()
    let here = visiblePosition
    held = true
    carried = false
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    position = here
    removeAnimation(forKey: "landing")
    CATransaction.commit()
    return here
  }

  func carry(to point: CGPoint) {
    guard held else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if !carried {
      carried = true
      for piece in pieces.values { piece.removeAnimation(forKey: "pose") }
    }
    position = point
    CATransaction.commit()
  }

  func putDown() {
    guard held else { return }
    held = false
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    let from = position.y
    position.y = Self.floorY
    if !reduced && from > Self.floorY + 1 {
      let landing = CABasicAnimation(keyPath: "position.y")
      landing.fromValue = from
      landing.toValue = Self.floorY
      landing.duration = min(0.55, max(0.14, sqrt(Double(from - Self.floorY) / 1400)))
      landing.timingFunction = CAMediaTimingFunction(name: .easeIn)
      add(landing, forKey: "landing")
    }
    CATransaction.commit()
  }

  func setActive(_ value: Bool) {
    guard active != value else { return }
    active = value
    if !value {
      pauseWander()
      putDown()
      removeAnimation(forKey: "landing")
    }
    updateMotion()
  }

  func setReduced(_ value: Bool) {
    guard reduced != value else { return }
    reduced = value
    if value {
      pauseWander()
      removeAnimation(forKey: "landing")
    }
    updateMotion()
  }

  private func updateMotion() {
    removeAnimation(forKey: "camera")
    for piece in pieces.values { piece.removeAllAnimations() }
    guard active, !reduced else { return }
    let breath = CAKeyframeAnimation(keyPath: "transform.scale.y")
    breath.values = [1, 1.017, 1, 1]
    breath.keyTimes = [0, 0.39, 0.82, 1]
    breath.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
    breath.duration = 3.2
    breath.repeatCount = .infinity
    pieces[.sit]?.add(breath, forKey: "breath")
  }

  func celebrate() { react(.play) }
  func feed() { react(.meal) }
  func pet() { react(.pet) }

  private func react(_ event: MapleMotion) {
    pauseWander()
    run(event)
  }

  func pauseWander() {
    wander.deferWalk(at: CACurrentMediaTime())
    guard animation(forKey: "wander") != nil else { return }
    let here = visiblePosition
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    position = here
    removeAnimation(forKey: "wander")
    for piece in pieces.values { piece.removeAnimation(forKey: "gait") }
    CATransaction.commit()
  }

  func considerWandering(within range: ClosedRange<CGFloat>) {
    let time = CACurrentMediaTime()
    guard active, !held, !reduced, time > poseUntil,
      animation(forKey: "wander") == nil, animation(forKey: "landing") == nil,
      let trip = wander.plan(from: position.x, within: range, at: time)
    else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    setAffineTransform(CGAffineTransform(scaleX: trip.direction, y: 1))
    position.x = trip.to
    let slide = CABasicAnimation(keyPath: "position.x")
    slide.fromValue = trip.from
    slide.toValue = trip.to
    slide.duration = trip.duration
    slide.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    add(slide, forKey: "wander")
    animate(trip.tracks, key: "gait", start: convertTime(time, from: nil))
    CATransaction.commit()
  }
  func stroke() {
    guard CACurrentMediaTime() >= poseUntil else { return }
    pet()
  }

  private func run(_ event: MapleMotion) {
    guard active, !held else { return }
    let motion = reduced ? .still : event
    let time = CACurrentMediaTime()
    poseUntil = time + motion.duration
    let start = convertTime(time, from: nil)
    for piece in pieces.values { piece.removeAnimation(forKey: "pose") }
    animate(motion.tracks, key: "pose", start: start)

    // Keep Maple and the toy framed together in the enlarged studio portrait.
    let scale = affineTransform().a
    guard !reduced, scale > 1.8, event == .meal || event == .play else { return }
    let zoom = CAKeyframeAnimation(keyPath: "transform.scale")
    let slide = CAKeyframeAnimation(keyPath: "position")
    let current = presentation() ?? self
    let target = min(scale, event == .meal ? 2.29 : 1.94)
    let centre = CGPoint(x: position.x - 18, y: position.y)
    zoom.values = [current.affineTransform().a, target, target, scale]
    slide.values = [current.position, centre, centre, position].map { NSValue(point: $0) }
    let camera = CAAnimationGroup()
    camera.duration = event == .meal ? 3.78 : 2.33
    for path in [slide, zoom] {
      path.keyTimes = event == .meal ? [0, 0.07, 0.865, 1] : [0, 0.12, 0.74, 1]
      path.timingFunctions = [
        .init(name: .easeOut), .init(name: .linear), .init(name: .easeInEaseOut),
      ]
      path.duration = camera.duration
    }
    camera.animations = [slide, zoom]
    camera.beginTime = start
    add(camera, forKey: "camera")
  }

  private func animate(_ tracks: [MaplePart: MapleMotion.Track], key: String, start: CFTimeInterval) {
    for (part, keys) in tracks {
      guard let first = keys.first, let last = keys.last else { continue }
      let times = keys.map { NSNumber(value: ($0.time - first.time) / (last.time - first.time)) }
      func path(_ name: String, _ values: [Any]) -> CAKeyframeAnimation {
        let path = CAKeyframeAnimation(keyPath: name)
        path.values = values
        path.keyTimes = times
        path.duration = last.time - first.time
        return path
      }
      let move = path(
        "position",
        keys.map {
          NSValue(
            point: CGPoint(x: Self.footprint.x + $0.point.x, y: Self.footprint.y + $0.point.y))
        })
      let turn = path("transform.rotation.z", keys.map { $0.angle })
      let fade = path("opacity", keys.map { $0.opacity })
      let animation = CAAnimationGroup()
      animation.animations = [move, turn, fade]
      animation.duration = move.duration
      animation.beginTime = start + first.time
      pieces[part]?.add(animation, forKey: key)
    }
  }
}

struct MapleView: NSViewRepresentable {
  let play: Int
  let meal: Int
  @Environment(\.accessibilityReduceMotion) private var reduced

  init(play: Int, meal: Int) {
    self.play = play
    self.meal = meal
  }

  func makeNSView(context: Context) -> Portrait {
    Portrait(play: play, meal: meal)
  }

  func updateNSView(_ view: Portrait, context: Context) {
    view.cat.setReduced(reduced)
    if view.meal != meal { view.cat.feed() } else if view.play != play { view.cat.celebrate() }
    view.meal = meal
    view.play = play
  }

  static func dismantleNSView(_ view: Portrait, coordinator: ()) {
    view.cat.setActive(false)
  }

  final class Portrait: NSView {
    let cat = MapleLayer()
    var play: Int
    var meal: Int

    init(play: Int, meal: Int) {
      self.play = play
      self.meal = meal
      super.init(frame: .zero)
      layer = CALayer()
      wantsLayer = true
      cat.anchorPoint = CGPoint(x: 0.5, y: MapleLayer.footprint.y / cat.bounds.height)
      layer?.addSublayer(cat)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var petArea: NSTrackingArea?

    override func mouseEntered(with event: NSEvent) {
      cat.stroke()
    }

    // A trackpad tap can reach the portrait without a preceding mouseEntered,
    // for example when the view changed below a stationary pointer.
    override var mouseDownCanMoveWindow: Bool { false }
    override func mouseDown(with event: NSEvent) {
      if petArea?.rect.contains(convert(event.locationInWindow, from: nil)) == true {
        cat.stroke()
      } else {
        super.mouseDown(with: event)
      }
    }

    override func layout() {
      super.layout()
      let scale = min(bounds.width / 107, bounds.height / 96)
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      cat.position = CGPoint(x: bounds.midX, y: max(scale * 7, bounds.midY - 35 * scale))
      cat.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
      CATransaction.commit()
      let rect = CGRect(
        x: cat.position.x - 35 * scale, y: cat.position.y,
        width: 72 * scale, height: 71 * scale)
      if petArea?.rect != rect {
        if let petArea { removeTrackingArea(petArea) }
        let area = NSTrackingArea(
          rect: rect, options: [.mouseEnteredAndExited, .activeAlways, .enabledDuringMouseDrag],
          owner: self, userInfo: nil)
        addTrackingArea(area)
        petArea = area
      }
    }

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      let center = NotificationCenter.default
      center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
      if let window {
        center.addObserver(
          self, selector: #selector(updateVisibility),
          name: NSWindow.didChangeOcclusionStateNotification, object: window)
      }
      updateVisibility()
    }

    override func viewDidHide() {
      super.viewDidHide()
      cat.setActive(false)
    }
    override func viewDidUnhide() {
      super.viewDidUnhide()
      updateVisibility()
    }

    @objc private func updateVisibility() {
      cat.setActive(
        !isHiddenOrHasHiddenAncestor && window?.occlusionState.contains(.visible) == true)
    }
  }
}
