import AppKit

// Handle the fixture's title drag through AppKit events so the overlay and
// window geometry remain on the same live run loop during mouse tracking.
final class FixtureWindow: NSWindow {
  private var dragStart: (mouse: CGPoint, origin: CGPoint)?
  var isDraggingTitleBar: Bool { dragStart != nil }
  var onDragStarted: (() -> Void)?
  var onDragCancelled: (() -> Void)?
  var onMiniaturize: (() -> Bool)?
  private var miniaturizePending = false

  override func performMiniaturize(_ sender: Any?) { miniaturize(sender) }

  override func miniaturize(_ sender: Any?) {
    guard !miniaturizePending else { return }
    if styleMask.contains(.miniaturizable), isVisible, !isMiniaturized,
      onMiniaturize?() == true {
      // Give SpriteKit a presentation turn before Dock takes the window.
      // This also keeps its tracking animation out of the first fall frame.
      miniaturizePending = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30) { [weak self] in
        self?.finishMiniaturize()
      }
    } else {
      super.miniaturize(sender)
    }
  }

  private func finishMiniaturize() {
    miniaturizePending = false
    guard isVisible && !isMiniaturized else { return }
    super.miniaturize(nil)
  }

  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
      let point = event.locationInWindow
      if event.clickCount == 1, !styleMask.contains(.fullScreen),
        point.x >= 78, point.y >= frame.height - 30, point.y < frame.height {
        makeKeyAndOrderFront(nil)
        dragStart = (convertPoint(toScreen: point), frame.origin)
        onDragStarted?()
        return
      }
    case .leftMouseDragged:
      if let start = dragStart {
        let mouse = convertPoint(toScreen: event.locationInWindow)
        setFrameOrigin(CGPoint(x: start.origin.x + mouse.x - start.mouse.x,
                               y: start.origin.y + mouse.y - start.mouse.y))
        return
      }
    case .leftMouseUp:
      if dragStart != nil {
        dragStart = nil
        return
      }
    case .keyDown:
      if event.keyCode == 53, let start = dragStart {
        dragStart = nil
        setFrameOrigin(start.origin)
        onDragCancelled?()
        return
      }
    default:
      break
    }
    super.sendEvent(event)
  }
}
