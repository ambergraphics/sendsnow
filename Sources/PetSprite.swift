import AppKit
import SpriteKit

/// Position the node at the centre of its footprint. Internal actions never move the root.
final class PetSprite: SKNode {
  private var pieces: [MaplePart: SKSpriteNode] = [:]

  init(name: String) {
    super.init()
    self.name = name
    _ = sprite(.shadow)
    let cat = sprite(.sit)
    if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      let breathe = SKAction.scaleY(to: 1.017, duration: 1.25)
      let rest = SKAction.scaleY(to: 1, duration: 1.37)
      breathe.timingMode = .easeInEaseOut
      rest.timingMode = .easeInEaseOut
      cat?.run(.repeatForever(.sequence([breathe, rest, .wait(forDuration: 0.58)])))
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  // Delivery cards have less space, so the visitor waves without chasing the yarn.
  func celebrate() { react(name == "companion" ? .play : .greeting) }
  func feed() { react(.meal) }
  func pet() { react(.pet) }

  private var hover = MapleHover()
  private var wander = MapleWander()
  private var poseUntil: TimeInterval = 0
  private(set) var held = false
  private var carried = false

  func pickUp() {
    pauseWander()
    held = true
    carried = false
  }

  func carry(to point: CGPoint) {
    guard held else { return }
    if !carried {
      carried = true
      resetPieces(key: "pose")
    }
    position = point
  }

  func putDown() {
    held = false
    wander.deferWalk(at: ProcessInfo.processInfo.systemUptime)
  }

  func trackPointer(_ point: CGPoint) {
    let relative = CGPoint(x: (point.x - position.x) * xScale, y: point.y - position.y)
    guard !held, hover.entered(relative), !isHidden,
      ProcessInfo.processInfo.systemUptime >= poseUntil else { return }
    pet()
  }

  func considerWandering(within range: ClosedRange<CGFloat>, reduced: Bool) {
    if reduced {
      if action(forKey: "wander") != nil { pauseWander() }
      return
    }
    guard !held, !isHidden, action(forKey: "wander") == nil else { return }
    let time = ProcessInfo.processInfo.systemUptime
    guard time > poseUntil, let trip = wander.plan(from: position.x, within: range, at: time)
    else { return }
    xScale = trip.direction
    let slide = SKAction.moveTo(x: trip.to, duration: trip.duration)
    slide.timingMode = .easeInEaseOut
    run(slide, withKey: "wander")
    animate(trip.tracks, key: "gait")
  }

  func pauseWander() {
    wander.deferWalk(at: ProcessInfo.processInfo.systemUptime)
    guard action(forKey: "wander") != nil else { return }
    removeAction(forKey: "wander")
    resetPieces(key: "gait")
  }

  private func react(_ event: MapleMotion) {
    guard !held else { return }
    pauseWander()
    performMotion(event)
  }

  private func sprite(_ part: MaplePart) -> SKSpriteNode? {
    if let existing = pieces[part] { return existing }
    guard let image = part.image else { return nil }
    let node = SKSpriteNode(texture: SKTexture(cgImage: image))
    node.size = part.size(for: image)
    node.anchorPoint = part.anchor
    node.alpha = part.restingOpacity
    node.zPosition = CGFloat(MaplePart.allCases.firstIndex(of: part) ?? 0) * 0.01
    addChild(node)
    pieces[part] = node
    return node
  }

  private func resetPieces(key: String) {
    for (part, node) in pieces {
      node.removeAction(forKey: key)
      node.alpha = part.restingOpacity
      node.zRotation = 0
      node.position = .zero
    }
  }

  private func performMotion(_ event: MapleMotion) {
    let motion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .still : event
    poseUntil = ProcessInfo.processInfo.systemUptime + motion.duration
    resetPieces(key: "pose")
    animate(motion.tracks, key: "pose")
  }

  private func animate(_ tracks: [MaplePart: MapleMotion.Track], key: String) {
    for (part, keys) in tracks {
      guard let node = sprite(part), let first = keys.first else { continue }
      node.position = first.point
      node.zRotation = first.angle
      node.alpha = first.opacity
      var actions: [SKAction] = [.wait(forDuration: first.time)]
      for (a, b) in zip(keys, keys.dropFirst()) {
        let duration = b.time - a.time
        actions.append(
          .group([
            .move(to: b.point, duration: duration),
            .rotate(toAngle: b.angle, duration: duration, shortestUnitArc: true),
            .fadeAlpha(to: b.opacity, duration: duration),
          ]))
      }
      node.run(.sequence(actions), withKey: key)
    }
  }
}
