import AppKit

// The lab previews the hold gesture in isolation.
final class LabSendPreview {
  private let panel: NSPanel
  private let label = NSTextField(labelWithString: "Send")
  private weak var activeBall: Snowball?

  init() {
    panel = NSPanel(contentRect: CGRect(origin: .zero, size: SnowSendTarget.size),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.ignoresMouseEvents = true
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    let content = NSView(frame: CGRect(origin: .zero, size: SnowSendTarget.size))
    content.wantsLayer = true
    content.layer?.cornerRadius = SnowSendTarget.size.height / 2
    content.layer?.borderWidth = 1
    label.font = .systemFont(ofSize: 15, weight: .semibold)
    label.alignment = .center
    label.frame = content.bounds.insetBy(dx: 4, dy: 13)
    content.addSubview(label)
    panel.contentView = content
  }

  func handle(_ gesture: DesktopSnowGesture, for ball: Snowball, origin: CGPoint,
              screen: NSScreen) -> Bool {
    switch gesture {
    case let .drag(from, to):
      if activeBall !== ball {
        let start = CGPoint(x: origin.x + from.x, y: origin.y + from.y)
        let frame = SnowSendTarget.frame(near: start, inside: screen.visibleFrame)
        guard !frame.isEmpty else { return false }
        panel.setFrame(frame, display: false)
        activeBall = ball
      }
      let point = CGPoint(x: origin.x + to.x, y: origin.y + to.y)
      let highlighted = panel.frame.contains(point)
      panel.contentView?.layer?.backgroundColor = (highlighted
        ? NSColor.white : NSColor(srgbRed: 0.25, green: 0.20, blue: 0.33, alpha: 0.96)).cgColor
      panel.contentView?.layer?.borderColor = NSColor.white.withAlphaComponent(0.65).cgColor
      label.textColor = highlighted ? .black : .white
      if !panel.isVisible { panel.orderFrontRegardless() }
    case let .release(at, velocity):
      guard activeBall === ball else { return false }
      let point = CGPoint(x: origin.x + at.x, y: origin.y + at.y)
      let caught = SnowSendTarget.caught(point, velocity: velocity, by: panel.frame)
      dismiss()
      if caught { DispatchQueue.main.async { [weak ball] in ball?.reset() } }
      return caught
    case .end:
      if activeBall === ball { dismiss() }
    }
    return false
  }

  func dismiss() {
    panel.orderOut(nil)
    activeBall = nil
  }
}
