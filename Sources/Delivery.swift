import AppKit
import SpriteKit

extension Snow {
  // A delivery never borrows the draggable ball or changes the user's current throw.
  func receiveGift(from sender: String, note: String, pet: String) {
    childNode(withName: "incomingGift")?.removeFromParent()
    let gift = SKNode()
    gift.name = "incomingGift"
    gift.zPosition = 40
    addChild(gift)

    let message = String(note.prefix(120))
    let visitor = pet.isEmpty ? nil : PetSprite(name: pet)
    let inset: CGFloat = visitor == nil ? 77 : 92
    let width = min(390, max(180, size.width - 44))
    let content = width - inset - 20
    func label(_ text: String, _ points: CGFloat, _ weight: NSFont.Weight, _ color: NSColor)
      -> SKLabelNode
    {
      let node = SKLabelNode()
      node.attributedText = NSAttributedString(
        string: text,
        attributes: [
          .font: NSFont.systemFont(ofSize: points, weight: weight),
          .foregroundColor: color,
        ])
      node.numberOfLines = 0
      node.preferredMaxLayoutWidth = content
      node.lineBreakMode = .byCharWrapping
      node.horizontalAlignmentMode = .left
      node.verticalAlignmentMode = .top
      node.zPosition = 1
      return node
    }
    let title = label(
      "From " + String(sender.prefix(20)), 13, .semibold,
      NSColor(srgbRed: 1, green: 0.84, blue: 0.62, alpha: 1))
    let body = label(
      message.isEmpty ? "A snowball for you!" : message, 16, .medium,
      NSColor.white)
    let height = max(84, ceil(title.frame.height + body.frame.height) + 44)
    let bounds = CGRect(x: -width / 2, y: -height / 2, width: width, height: height)
    let backdrop = NSImage(size: bounds.size, flipped: false) { rect in
      let panel = NSBezierPath(
        roundedRect: rect.insetBy(dx: 0.6, dy: 0.6), xRadius: 21, yRadius: 21)
      NSGradient(colors: [
        NSColor(srgbRed: 0.49, green: 0.18, blue: 0.22, alpha: 0.98),
        NSColor(srgbRed: 0.24, green: 0.12, blue: 0.21, alpha: 0.98),
        NSColor(srgbRed: 0.35, green: 0.16, blue: 0.26, alpha: 0.98),
      ])?.draw(in: panel, angle: -16)
      NSColor.white.withAlphaComponent(0.35).setStroke()
      panel.stroke()
      return true
    }
    let card = SKSpriteNode(texture: SKTexture(image: backdrop), size: bounds.size)
    if visitor == nil {
      let icon = SKSpriteNode(imageNamed: "Letter")
      icon.size = CGSize(width: 49, height: 49)
      icon.position.x = bounds.minX + 40
      icon.zPosition = 1
      card.addChild(icon)
    }
    title.position = CGPoint(x: bounds.minX + inset, y: bounds.maxY - 17)
    body.position = CGPoint(x: title.position.x, y: title.position.y - title.frame.height - 6)
    card.addChild(title)
    card.addChild(body)
    if let visitor {
      visitor.position = CGPoint(x: bounds.minX + 46, y: -36)
      visitor.zPosition = 2
      card.addChild(visitor)
    }

    // Keep the note near the lower right, above both the Dock and the grip.
    let target = CGPoint(
      x: size.width - width / 2 - 22,
      y: min(size.height / 2, 108 + height / 2))
    card.position = target
    card.alpha = 0
    gift.addChild(card)
    let motion = !reduced
    if motion {
      let ball = SKSpriteNode(imageNamed: "Love")
      ball.size = CGSize(width: 58, height: 58)
      ball.position = CGPoint(x: size.width + 32, y: target.y + 50)
      gift.addChild(ball)
      let start = ball.position
      let arc = SKAction.customAction(withDuration: 0.64) { node, elapsed in
        let t = min(1, elapsed / 0.64)
        node.position.x = start.x + (target.x - start.x) * t
        node.position.y = target.y + (1 - t) * (50 + 315 * t)
        node.zRotation = (t - 1) * 2 * .pi
      }
      ball.run(.sequence([arc, .removeFromParent()]))
    }
    let reveal = SKAction.run { [weak self, weak card, weak visitor] in
      guard let self, let card else { return }
      if motion {
        for _ in 0..<24 where self.flakes.count < 600 {
          self.spawn(target, velocity: .random(in: -350...350))
          self.flakes.last?.vy = .random(in: 30...280)
          self.flakes.last?.generation = 1
        }
        card.setScale(0.82)
        let expand = SKAction.scale(to: 1, duration: 0.27)
        expand.timingMode = .easeOut
        card.run(expand)
        visitor?.celebrate()
      }
      card.run(.fadeIn(withDuration: 0.16))
    }
    gift.run(
      .sequence([
        .wait(forDuration: motion ? 0.64 : 0), reveal,
        .wait(forDuration: 4 + Double(message.count) / 17),
        .fadeOut(withDuration: 0.3), .removeFromParent(),
      ]))
  }
}
