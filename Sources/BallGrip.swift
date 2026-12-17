import Cocoa
import SpriteKit

final class GripPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override func resignKey() {
    super.resignKey()
    guard let grip = contentView as? BallGrip else { return }
    grip.cancelScoopPress()
    if let scene = grip.scene, scene.ball.holder === grip {
      scene.ball.cancel(in: scene)
    }
  }
}

final class BallGrip: NSView {
  weak var scene: Snow?
  var isDrift = false
  var showsScoopCapsule = false
  private let capsuleStroke: CGFloat = 6
  private let capsuleGap: CGFloat = 4
  var overFigure = false
  var overPacked = false
  weak var bank: Bank?
  private var scoopPress: (point: CGPoint, time: Double)? {
    didSet { if showsScoopCapsule { needsDisplay = true } }
  }
  private let scoopDragDistance: CGFloat = 6
  var isWaitingForScoopDrag: Bool { scoopPress != nil }
  func cancelScoopPress() { scoopPress = nil }
  override var acceptsFirstResponder: Bool { true }
  override var needsPanelToBecomeKey: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func draw(_ dirtyRect: NSRect) {
    if overPacked {
      NSColor.white.withAlphaComponent(0.012).setFill()
      NSBezierPath(ovalIn: bounds).fill()
      return
    }
    guard let scene else { return }
    if isDrift {
      guard scene.ball.phase == .ready || scene.ball.phase == .parked else { return }
      NSColor.white.withAlphaComponent(0.012).setFill()
      bounds.fill()
      if !overFigure, let bank, let window {
        if showsScoopCapsule {
          let leftOnBank = window.frame.minX - scene.origin.x - bank.edge.minX
          drawScoopCapsule(on: bank, leftOnBank: leftOnBank)
          return
        }
        // A short sheen rides the snow under the open-hand cursor.
        let minX = window.frame.minX - scene.origin.x
        let line = NSBezierPath()
        let left = max(0, bounds.midX - 10)
        let right = min(bounds.maxX, bounds.midX + 10)
        for x in stride(from: left, through: right, by: 2) {
          let y = bank.surfaceHeight(bank.index(minX + x))
          let point = CGPoint(x: x, y: min(bounds.maxY - 1, y + 1.5))
          if x == left { line.move(to: point) } else { line.line(to: point) }
        }
        line.lineWidth = 2
        line.lineCapStyle = .round
        NSColor(srgbRed: 0.59, green: 0.82, blue: 1, alpha: 0.95).setStroke()
        line.stroke()
      }
      return
    }
    guard scene.ball.phase == .ready else { return }
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(srgbRed: 0.04, green: 0.13, blue: 0.27, alpha: 0.42)
    shadow.shadowOffset = NSSize(width: 0, height: -2)
    shadow.shadowBlurRadius = 3
    shadow.set()
    Snowball.art.draw(in: bounds.insetBy(dx: 4, dy: 4))
    NSGraphicsContext.restoreGraphicsState()
  }

  func scoopCapsulePath(on bank: Bank, leftOnBank: CGFloat) -> CGPath? {
    let width = min(40, bounds.width - capsuleStroke - 2)
    guard width > 8 else { return nil }
    let x = bounds.midX - width / 2
    func crest(_ localX: CGFloat) -> CGFloat {
      bank.surface(leftOnBank + localX) - 1 // The panel starts one point above the roof.
    }
    func average(_ x: CGFloat) -> CGFloat {
      (crest(x - 12) + 2 * crest(x - 6) + 3 * crest(x) + 2 * crest(x + 6) + crest(x + 12)) / 9
    }
    let middle = average(bounds.midX)
    let left = min(3.5, max(-3.5, (average(x) - middle) * 0.65))
    let right = min(3.5, max(-3.5, (average(x + width) - middle) * 0.65))
    let control = -(left + right) / 2
    let highest = (0...20).map { sample in
      let t = CGFloat(sample) / 20
      let u = 1 - t
      let curve = u * u * left + 2 * t * u * control + t * t * right
      return crest(x + t * width) - curve
    }.max() ?? 0
    let outerRadius = (capsuleStroke + 1) / 2
    let lift = highest + capsuleGap + outerRadius
    let path = CGMutablePath()
    path.move(to: CGPoint(x: x, y: left + lift))
    path.addQuadCurve(to: CGPoint(x: x + width, y: right + lift),
                      control: CGPoint(x: bounds.midX, y: control + lift))
    guard path.boundingBoxOfPath.maxY + outerRadius <= bounds.maxY else { return nil }
    return path
  }

  func scoopCapsuleContains(_ point: CGPoint, on bank: Bank) -> Bool {
    guard showsScoopCapsule, let scene, let window else { return false }
    let panelX = window.frame.minX - scene.origin.x
    let panelY = window.frame.minY - scene.origin.y
    let localPoint = CGPoint(x: point.x - panelX, y: point.y - panelY)
    guard bounds.contains(localPoint),
          let path = scoopCapsulePath(on: bank, leftOnBank: panelX - bank.edge.minX)
    else { return false }
    return path.copy(strokingWithWidth: capsuleStroke + 4, lineCap: .round, lineJoin: .round,
                     miterLimit: 1).contains(localPoint)
  }

  private func drawScoopCapsule(on bank: Bank, leftOnBank: CGFloat) {
    guard let path = scoopCapsulePath(on: bank, leftOnBank: leftOnBank),
          let context = NSGraphicsContext.current?.cgContext else { return }
    let frame = path.boundingBoxOfPath
    context.saveGState()
    defer { context.restoreGState() }
    if isWaitingForScoopDrag {
      context.translateBy(x: frame.midX, y: frame.midY)
      context.scaleBy(x: 0.96, y: 0.96)
      context.translateBy(x: -frame.midX, y: -frame.midY)
    }
    context.setLineCap(.round)
    context.setStrokeColor(NSColor(white: 0.98, alpha: 0.64).cgColor)
    context.setLineWidth(capsuleStroke + 1)
    context.addPath(path)
    context.strokePath()
    context.setStrokeColor(NSColor(white: isWaitingForScoopDrag ? 0.24 : 0.35, alpha: 0.99).cgColor)
    context.setLineWidth(capsuleStroke)
    context.addPath(path)
    context.strokePath()
  }
  private func location(_ event: NSEvent) -> CGPoint {
    guard let scene, let window else { return .zero }
    let p = window.convertPoint(toScreen: event.locationInWindow)
    return CGPoint(x: p.x - scene.origin.x, y: p.y - scene.origin.y)
  }
  override func mouseDown(with event: NSEvent) {
    guard let scene else { return }
    if overPacked {
      scene.ball.grabAvailableBall(location(event), at: event.timestamp, in: scene, grip: self)
      guard scene.ball.phase == .held else { return }
    } else if isDrift && !overFigure {
      guard scene.ball.phase == .ready || scene.ball.phase == .parked else { return }
      let p = location(event)
      let handle = self.bank.flatMap { scoopCapsuleContains(p, on: $0) ? $0 : nil }
      guard let bank = scene.grabbableBank(at: p) ?? handle else { return }
      self.bank = bank
      scoopPress = (p, event.timestamp)
    } else if overFigure {
      guard scene.ball.prepareScoop(in: scene) else { return }
      scene.ball.pickup(location(event), at: event.timestamp, in: scene, grip: self)
      guard scene.ball.phase == .held else { return }
    } else {
      guard scene.ball.phase == .ready else { return }
      scene.ball.begin(location(event), at: event.timestamp)
    }
    window?.makeKey()
    window?.makeFirstResponder(self)
    if scoopPress == nil { NSCursor.closedHand.set() }
  }
  override func mouseDragged(with event: NSEvent) {
    guard let scene else { return }
    let p = location(event)
    if let press = scoopPress {
      guard hypot(p.x - press.point.x, p.y - press.point.y) >= scoopDragDistance else { return }
      cancelScoopPress()
      guard let bank, scene.banks.contains(where: { $0 === bank }),
        scene.ball.prepareScoop(in: scene)
      else { return }
      scene.ball.scoop(press.point, at: press.time, bank: bank, grip: self)
      NSCursor.closedHand.set()
    }
    scene.ball.move(p, at: event.timestamp, in: scene)
  }
  override func mouseUp(with event: NSEvent) {
    defer { NSCursor.arrow.set() }
    guard let scene else { return }
    let p = location(event)
    if let press = scoopPress {
      cancelScoopPress()
      guard hypot(p.x - press.point.x, p.y - press.point.y) < scoopDragDistance,
        let bank, scene.banks.contains(where: { $0 === bank })
      else { return }
      scene.extras.place(at: p, radius: 24, on: bank, in: scene)
      return
    }
    scene.ball.release(p, at: event.timestamp, in: scene)
  }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 {
      cancelScoopPress()
      if let scene { scene.ball.cancel(in: scene) }
      NSCursor.arrow.set()
    } else {
      super.keyDown(with: event)
    }
  }
  static func panel(for screen: NSScreen, scene: Snow, drift: Bool = false) -> GripPanel {
    let area = screen.visibleFrame
    let frame = CGRect(x: area.maxX - 78, y: area.minY + 24, width: 50, height: 50)
    let panel = GripPanel(
      contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
      defer: false)
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.isMovable = false
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    panel.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary,
    ]
    let grip = BallGrip(frame: CGRect(origin: .zero, size: frame.size))
    grip.toolTip = "Roll left, then flick up. Press Esc to cancel."
    grip.scene = scene
    panel.contentView = grip
    if drift {
      grip.isDrift = true
      grip.toolTip = nil
      scene.scoopPanel = panel
      return panel
    }
    scene.ball.home = CGPoint(x: frame.midX - scene.origin.x, y: frame.midY - scene.origin.y)
    scene.ball.grip = grip
    scene.ball.attach(scene)
    return panel
  }
}

extension Snow {
  private var snowInputCeiling: CGFloat {
    smoothTopEdge ? screenGeometry?.ceiling ?? size.height : .infinity
  }

  func grabbableBank(at p: CGPoint, approach: CGFloat = 0) -> Bank? {
    guard p.y < snowInputCeiling, !popupRects.contains(where: { $0.contains(p) }) else { return nil }
    return banks.first { bank in
      guard (bank.edge.minX...bank.edge.maxX).contains(p.x) else { return false }
      let height = bank.surfaceHeight(bank.index(p.x))
      return p.y >= bank.edge.minY + 1 && p.y < bank.edge.minY + max(9, height + 4) + approach
        && (height > 0.7 || extras.hasFigure(near: p.x, on: bank))
    }
  }

  @discardableResult
  func updateScoop(at p: CGPoint, dragging: Bool) -> Bool {
    guard let panel = scoopPanel, let view = panel.contentView as? BallGrip else { return false }
    if view.isWaitingForScoopDrag || (ball.phase == .held && ball.holder === view) { return true }

    func close() -> Bool {
      if panel.isVisible { panel.orderOut(nil) }
      view.bank = nil
      view.overFigure = false
      view.overPacked = false
      return false
    }

    func clipInput(_ frame: CGRect) -> CGRect {
      let highestY = min(frame.maxY, origin.y + snowInputCeiling)
      return CGRect(x: frame.minX, y: frame.minY, width: frame.width,
                    height: max(0, highestY - frame.minY))
    }

    guard directScoop, !dragging, piles,
      p.y < snowInputCeiling, !popupRects.contains(where: { $0.contains(p) }) else { return close() }
    if let packed = ball.packedBall(at: p) {
      panel.ignoresMouseEvents = false
      view.overPacked = true
      view.overFigure = false
      view.bank = nil
      let c = packed.body.position
      let r = packed.packedHitRadius
      let frame = clipInput(CGRect(x: (origin.x + c.x - r).rounded(), y: (origin.y + c.y - r).rounded(),
                                   width: ceil(r * 2), height: ceil(r * 2)))
      if panel.frame != frame { panel.setFrame(frame, display: false) }
      view.needsDisplay = true
      if !panel.isVisible { panel.orderFrontRegardless() }
      return true
    }
    guard ball.phase == .ready || ball.phase == .parked else { return close() }
    view.overPacked = false
    if let cat = maple, abs(p.x - cat.position.x) < 34, p.y >= 0, p.y < cat.position.y + 8 {
      return close()
    }
    if ball.canStartScoop, let rect = extras.figureRect(at: p) {
      panel.ignoresMouseEvents = false
      view.overFigure = true
      view.bank = nil
      let frame = clipInput(rect.offsetBy(dx: origin.x, dy: origin.y))
      if panel.frame != frame { panel.setFrame(frame, display: true) }
      if !panel.isVisible { panel.orderFrontRegardless() }
      return true
    }
    let hit = grabbableBank(at: p)
    guard let bank = hit ?? (view.showsScoopCapsule ? grabbableBank(at: p, approach: 14) : nil)
    else { return close() }

    // Only the nearby snow can catch clicks. The title bar and other parts of
    // the same window stay reachable while the pointer leaves this spot.
    let y = bank.edge.minY + 1
    var left = max(bank.edge.minX, floor(p.x - 26))
    var right = min(bank.edge.maxX, ceil(p.x + 26))
    let inputHeight = max(9, bank.surfaceHeight(bank.index(p.x)) + 4)
    let displayHeight: CGFloat
    if view.showsScoopCapsule {
      let indices = bank.index(left)...bank.index(right)
      let crest = indices.map { bank.surfaceHeight($0) }.max() ?? 0
      displayHeight = max(inputHeight, crest + 16)
    } else {
      displayHeight = inputHeight
    }
    let height = min(ceil(displayHeight), snowInputCeiling - y)
    guard height > 0 else { return close() }
    for rect in popupRects where rect.minY < y + height && rect.maxY > y {
      if rect.maxX <= p.x { left = max(left, rect.maxX) }
      if rect.minX > p.x { right = min(right, rect.minX) }
    }
    guard right > left else { return close() }
    let frame = CGRect(x: left + origin.x, y: y + origin.y, width: right - left, height: height)
    let changed = view.overFigure || view.bank !== bank || panel.frame != frame
    view.overFigure = false
    view.bank = bank
    if panel.frame != frame { panel.setFrame(frame, display: false) }
    let acceptsInput = hit != nil || view.scoopCapsuleContains(p, on: bank)
    panel.ignoresMouseEvents = !acceptsInput
    if changed || view.showsScoopCapsule { view.needsDisplay = true }
    if !panel.isVisible { panel.orderFrontRegardless() }
    return acceptsInput
  }
}
