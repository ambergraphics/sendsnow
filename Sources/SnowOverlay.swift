import AppKit
import SpriteKit

// Both the desktop app and the snow laboratory use the same click-through
// compositor surface. The host decides when to present or suspend the scene.
struct SnowOverlay {
  let window: NSWindow
  let view: SKView
  let scene: Snow

  init(_ geometry: SnowScreenGeometry) {
    let frame = geometry.frame
    window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.setFrame(frame, display: false)
    window.backgroundColor = .clear
    window.isOpaque = false
    window.hasShadow = false
    window.ignoresMouseEvents = true
    window.level = .floating
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]

    view = SKView(frame: CGRect(origin: .zero, size: frame.size))
    Snow.configure(view)
    view.allowsTransparency = true
    view.preferredFramesPerSecond = 30
    window.contentView = view

    scene = Snow(size: frame.size)
    scene.backgroundColor = .clear
    scene.origin = frame.origin
    scene.screenGeometry = geometry
    WindowSnapshot.shared.register(scene)
  }
}
