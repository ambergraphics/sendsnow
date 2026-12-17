import SwiftUI

/// All coordinates are global AppKit points, including on displays left of or below the main one.
struct QuickPlacement {
  let screen: CGRect
  let visible: CGRect
  let menuHeight: CGFloat

  init(screen: CGRect, visible: CGRect, menuHeight: CGFloat) {
    self.screen = screen
    self.visible = screen.intersection(visible)
    self.menuHeight = menuHeight
  }

  init(_ display: NSScreen) {
    self.init(screen: display.frame, visible: display.visibleFrame,
              menuHeight: max(display.safeAreaInsets.top, NSStatusBar.system.thickness))
  }

  func frame(anchor: CGRect, pointer: CGPoint?) -> CGRect {
    let barBottom = screen.maxY - menuHeight
    // A mirrored status item can report the other display's button window.
    let local = screen.intersects(anchor) && anchor.midY >= barBottom - 1
      && (pointer.map { anchor.insetBy(dx: -3, dy: -3).contains($0) } ?? true)
    let center = local ? anchor.midX : (pointer?.x ?? visible.midX)
    let top = min(visible.maxY, barBottom, local ? anchor.minY : barBottom) - 6
    let width = min(QuickSnow.size.width, visible.width - 16)
    let height = min(QuickSnow.size.height, top - visible.minY - 8)
    guard width > 0, height > 0 else { return .zero }
    let x = min(max((center - width / 2).rounded(), visible.minX + 8), visible.maxX - width - 8)
    return CGRect(x: x, y: top - height, width: width, height: height)
  }
}

private struct QuickSurface: View {
  let controls: QuickSnow
  let size: CGSize

  var body: some View {
    let edge = RoundedRectangle(cornerRadius: 21, style: .continuous)
    Group {
      if size == QuickSnow.size {
        controls
      } else {
        ScrollView(size.width < QuickSnow.size.width ? [.horizontal, .vertical] : .vertical) {
          controls
        }
      }
    }
    .frame(width: size.width, height: size.height)
    .clipShape(edge)
    .overlay { edge.strokeBorder(.white.opacity(0.16)).allowsHitTesting(false) }
  }
}

/// Keep the entire surface below the status item, even if a popover would choose a side edge.
final class QuickPanel: NSPanel {
  private weak var button: NSStatusBarButton?
  private var outsideClick: Any?
  private var localClick: Any?

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  init?(button: NSStatusBarButton, controls: QuickSnow, pointer: CGPoint?) {
    guard let bar = button.window else { return nil }
    let anchor = bar.convertToScreen(button.convert(button.bounds, to: nil))
    let clicked = pointer.flatMap { p in NSScreen.screens.first { $0.frame.contains(p) } }
    guard let display = clicked ?? bar.screen ?? NSScreen.main else { return nil }
    let target = QuickPlacement(display).frame(anchor: anchor, pointer: pointer)
    guard !target.isEmpty else { return nil }
    super.init(contentRect: target, styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    self.button = button
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    isMovable = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .popUpMenu
    appearance = NSAppearance(named: .darkAqua)
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    let host = NSHostingView(rootView: QuickSurface(controls: controls, size: target.size))
    host.sizingOptions = []
    host.frame = CGRect(origin: .zero, size: target.size)
    contentView = host
    setFrame(target, display: false)
  }

  func present() {
    button?.highlight(true)
    makeKeyAndOrderFront(nil)
    // Observe mouse downs only while open. A second status click is handled by its action.
    let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    outsideClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
      self?.dismiss()
    }
    localClick = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
      if let self, event.window !== self, event.window !== self.button?.window { self.dismiss() }
      return event
    }
  }

  override func cancelOperation(_ sender: Any?) { dismiss() }

  @objc func dismiss() {
    if let outsideClick { NSEvent.removeMonitor(outsideClick) }
    if let localClick { NSEvent.removeMonitor(localClick) }
    outsideClick = nil
    localClick = nil
    button?.highlight(false)
    orderOut(nil)
    contentView = nil
  }
}
