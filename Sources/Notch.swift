import AppKit
import SwiftUI

/// The panel's top edge stays put. Resize the actual window, so there's never
/// a full-size invisible window intercepting clicks as the notch closes.
struct NotchMotion {
  struct Pose: Equatable {
    let size: CGSize
    let opacity: CGFloat

    func frame(under gap: CGRect, in visible: CGRect) -> CGRect {
      let x = (gap.midX - size.width / 2).rounded()
      let top = min(visible.maxY, gap.minY)
      return CGRect(
        x: max(visible.minX, min(x, visible.maxX - size.width)), y: top - size.height,
        width: size.width, height: size.height)
    }
  }

  static func pointer(_ point: CGPoint, in gap: CGRect, panel: CGRect?) -> Bool {
    // At the physical top edge mouseLocation can equal maxY, excluded by CGRect.contains.
    (point.x >= gap.minX && point.x < gap.maxX && point.y >= gap.minY && point.y <= gap.maxY)
      || panel?.contains(point) == true
  }

  let from: Pose
  let to: Pose
  let start: TimeInterval
  let duration: TimeInterval

  init(from: Pose, to: Pose, start: TimeInterval, reduced: Bool) {
    self.from = from
    self.to = to
    self.start = start
    let distance = max(
      abs(to.size.height - from.size.height) / SnowNotchView.size(expanded: true).height,
      abs(to.opacity - from.opacity))
    let base = to.opacity == 0 ? 0.235 : 0.32
    duration = reduced || from == to ? 0 : base * max(0.35, sqrt(distance))
  }

  func sample(_ now: TimeInterval) -> Pose {
    guard duration > 0, now < start + duration else { return to }
    guard now > start else { return from }
    let time = (now - start) / duration
    // Open sideways just ahead of the vertical reveal. Hide the contents
    // before shrinking back to the camera. Smooth endpoints prevent a snap.
    func progress(_ delay: Double, _ length: Double) -> Double {
      let t = min(1, max(0, (time - delay) / length))
      return t * t * (6 - 8 * t + 3 * t * t)
    }
    let closing = to.opacity == 0
    let width = progress(closing ? 0.14 : 0, closing ? 0.86 : 0.75)
    let height = progress(0, 1)
    let alpha = progress(closing ? 0 : 0.16, closing ? 0.65 : 0.84)
    return Pose(
      size: CGSize(
        width: (from.size.width + (to.size.width - from.size.width) * width).rounded(),
        height: (from.size.height + (to.size.height - from.size.height) * height).rounded()),
      opacity: from.opacity + (to.opacity - from.opacity) * alpha)
  }
}

/// The trigger occupies only the sensor housing. A separate window opens *below*
/// it so a collapsed notch never intercepts menu titles or status items.
final class SnowNotch: NSObject {
  private let model: SnowHome
  private let open: (SnowPage) -> Void
  private var sensor: NotchPanel?
  private var surface: NotchPanel?
  private var content: NotchHost?
  private var pending: DispatchWorkItem?
  private var motion: NotchMotion?
  private var visible = CGRect.zero
  private var stopFrames: (() -> Void)?
  private var enabled = false
  private var expanded = false

  init(model: SnowHome, open: @escaping (SnowPage) -> Void) {
    self.model = model
    self.open = open
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(reposition),
      name: NSApplication.didChangeScreenParametersNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(close), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
  }

  func update(enabled: Bool) {
    guard self.enabled != enabled else { return }
    self.enabled = enabled
    reposition()
  }

  @objc private func reposition() {
    close()
    sensor?.orderOut(nil)
    sensor = nil
    guard enabled else { return }

    for screen in NSScreen.screens {
      let top = screen.safeAreaInsets.top
      guard top > 0, let left = screen.auxiliaryTopLeftArea,
        let right = screen.auxiliaryTopRightArea, right.minX > left.maxX + 16,
        screen.visibleFrame.width >= SnowNotchView.width,
        min(screen.frame.maxY - top, screen.visibleFrame.maxY) - screen.visibleFrame.minY
          >= SnowNotchView.size(expanded: true).height
      else { continue }
      let gap = CGRect(
        x: left.maxX + 4, y: screen.frame.maxY - top,
        width: right.minX - left.maxX - 8, height: top)
      let trigger = NotchPanel(rect: gap)
      let area = NotchTrackingView(frame: CGRect(origin: .zero, size: gap.size))
      area.crossed = { [weak self] inside in self?.crossed(inside) }
      area.clicked = { [weak self] in self?.show(expanded: true) }
      trigger.contentView = area
      trigger.backgroundColor = .black
      trigger.orderFrontRegardless()
      sensor = trigger
      break
    }
  }

  private var pointerInside: Bool {
    guard let sensor else { return false }
    return NotchMotion.pointer(NSEvent.mouseLocation, in: sensor.frame, panel: surface?.frame)
  }

  private func crossed(_ inside: Bool) {
    pending?.cancel()
    pending = nil
    if inside && surface != nil {
      if motion?.to.opacity == 0 { show(expanded: expanded) }
      return
    }
    if !inside && surface == nil { return }
    // A short dwell skips passes across the menu bar and bridges the seam
    // between the camera and the panel as well as a fast move to the slider.
    let task = DispatchWorkItem { [weak self] in
      guard let self, self.sensor != nil else { return }
      self.pending = nil
      if inside {
        if self.pointerInside && NSEvent.pressedMouseButtons == 0 {
          self.show(expanded: true)
        }
      } else if !self.pointerInside && self.surface?.trackingPress == false
        && self.motion?.to.opacity != 0
      {
        // The pointer can reach a lower button before the reveal gets there.
        // The final animation frame rechecks the pointer without polling.
        if let target = self.motion?.to, let gap = self.sensor?.frame,
          target.frame(under: gap, in: self.visible).contains(NSEvent.mouseLocation)
        {
          return
        }
        self.transition(to: self.folded)
      }
    }
    pending = task
    DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? 0.11 : 0.17), execute: task)
  }

  private var folded: NotchMotion.Pose {
    // The trigger is inset four points on each side inside the camera.
    .init(size: CGSize(width: (sensor?.frame.width ?? 0) + 8, height: 1), opacity: 0)
  }

  private func show(expanded: Bool) {
    pending?.cancel()
    pending = nil
    guard let sensor, let screen = sensor.screen else { return }
    let root = SnowNotchView(
      model: model, expanded: expanded,
      expand: { [weak self] in
        guard let self else { return }
        self.show(expanded: !self.expanded)
      },
      open: { [weak self] page in
        self?.close()
        self?.open(page)
      }, reserveDetails: true)
    if let content {
      if self.expanded != expanded { content.rootView = root }
    } else {
      let panel = NotchPanel(rect: folded.frame(under: sensor.frame, in: screen.visibleFrame))
      let area = NotchTrackingView(frame: CGRect(origin: .zero, size: panel.frame.size))
      area.crossed = { [weak self] inside in self?.crossed(inside) }
      area.autoresizesSubviews = false
      area.wantsLayer = true
      area.layer?.backgroundColor = NSColor.black.cgColor
      area.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
      area.layer?.cornerCurve = .continuous
      area.layer?.masksToBounds = true
      // Only reveal a clipped portion of a stable SwiftUI layout. Avoid
      // remeasuring text and moving the slider's track on every frame.
      let host = NotchHost(rootView: root)
      host.sizingOptions = []
      host.frame = CGRect(origin: .zero, size: SnowNotchView.size(expanded: true))
      host.alphaValue = 0
      area.addSubview(host)
      panel.contentView = area
      panel.hasShadow = true
      panel.released = { [weak self] in
        guard let self, self.surface != nil else { return }
        if !self.pointerInside { self.crossed(false) }
      }
      surface = panel
      content = host
    }
    self.expanded = expanded
    transition(to: .init(size: SnowNotchView.size(expanded: expanded), opacity: 1))
    surface?.orderFrontRegardless()
  }

  private func transition(to target: NotchMotion.Pose) {
    guard let surface, let content, let screen = sensor?.screen else { return }
    // Reverse from what is actually on screen, even during a quick re-entry.
    let pose = NotchMotion.Pose(size: surface.frame.size, opacity: content.alphaValue)
    visible = screen.visibleFrame
    motion = NotchMotion(
      from: pose, to: target, start: CACurrentMediaTime(),
      reduced: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    step(self)
    guard motion != nil, stopFrames == nil else { return }
    if #available(macOS 14, *) {
      let link = screen.displayLink(target: self, selector: #selector(step(_:)))
      link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
      link.add(to: .main, forMode: .common)
      stopFrames = { link.invalidate() }
    } else {
      let timer = Timer(
        timeInterval: 1.0 / 60, target: self, selector: #selector(step(_:)), userInfo: nil,
        repeats: true)
      RunLoop.main.add(timer, forMode: .common)
      stopFrames = { timer.invalidate() }
    }
  }

  @objc private func step(_ source: Any) {
    guard let motion, let sensor, let surface, let content else {
      close()
      return
    }
    let pose = motion.sample(CACurrentMediaTime())
    if pose == motion.to && pose.opacity == 0 {
      close()
      return
    }
    let frame = pose.frame(under: sensor.frame, in: visible)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if frame != surface.frame { surface.setFrame(frame, display: false) }
    surface.contentView?.layer?.cornerRadius = min(26, frame.height / 2)
    content.setFrameOrigin(
      CGPoint(
        x: (frame.width - content.frame.width) / 2,
        y: frame.height - content.frame.height + 10 * (1 - pose.opacity)))
    content.alphaValue = pose.opacity
    CATransaction.commit()
    if pose == motion.to {
      stopMotion()
      surface.invalidateShadow()
      if !pointerInside && pending == nil && !surface.trackingPress { crossed(false) }
    }
  }

  private func stopMotion() {
    stopFrames?()
    stopFrames = nil
    motion = nil
  }

  @objc func close() {
    stopMotion()
    pending?.cancel()
    pending = nil
    surface?.orderOut(nil)
    surface = nil
    content = nil
    expanded = false
  }

  deinit {
    stopFrames?()
    pending?.cancel()
    surface?.orderOut(nil)
    sensor?.orderOut(nil)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    NotificationCenter.default.removeObserver(self)
  }
}

private final class NotchPanel: NSPanel {
  init(rect: NSRect) {
    super.init(
      contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    animationBehavior = .none
    hidesOnDeactivate = false
    isMovable = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    setFrame(rect, display: false)
  }

  override var canBecomeMain: Bool { false }
  override var canBecomeKey: Bool { false }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  private(set) var trackingPress = false
  var released: (() -> Void)?

  override func sendEvent(_ event: NSEvent) {
    if event.type == .leftMouseDown { trackingPress = true }
    super.sendEvent(event)
    // Sliders deliver a mouse-up even outside. Some native buttons instead
    // consume that event inside their mouse-down tracking loop.
    if trackingPress
      && (event.type == .leftMouseUp
        || (event.type == .leftMouseDown && NSEvent.pressedMouseButtons & 1 == 0))
    {
      trackingPress = false
      released?()
    }
  }
}

private final class NotchTrackingView: NSView {
  var crossed: ((Bool) -> Void)?
  var clicked: (() -> Void)?

  override init(frame: NSRect) {
    super.init(frame: frame)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect, .enabledDuringMouseDrag],
        owner: self))
  }
  required init?(coder: NSCoder) { fatalError() }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseEntered(with event: NSEvent) { crossed?(true) }
  override func mouseExited(with event: NSEvent) { crossed?(false) }
  override func mouseDown(with event: NSEvent) { clicked?() }
}

private final class NotchHost: NSHostingView<SnowNotchView> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct NotchOutline: Shape {
  func path(in rect: CGRect) -> Path {
    var p = Path()
    let r: CGFloat = 26
    p.move(to: .zero)
    p.addLine(to: CGPoint(x: rect.maxX, y: 0))
    p.addArc(
      tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
      tangent2End: CGPoint(x: rect.midX, y: rect.maxY), radius: r)
    p.addArc(tangent1End: CGPoint(x: 0, y: rect.maxY), tangent2End: .zero, radius: r)
    p.closeSubpath()
    return p
  }
}

private struct NotchPress: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) private var reduce
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .snowControlFocus()
      .opacity(configuration.isPressed ? 0.78 : 1)
      .scaleEffect(configuration.isPressed && !reduce ? 0.96 : 1)
      .animation(reduce ? nil : .easeOut(duration: 0.13), value: configuration.isPressed)
  }
}

struct SnowNotchView: View {
  @ObservedObject var model: SnowHome
  let expanded: Bool
  let expand: () -> Void
  let open: (SnowPage) -> Void
  private let reserveDetails: Bool
  @Environment(\.accessibilityReduceMotion) private var reduce
  static let width: CGFloat = 448
  static func size(expanded: Bool) -> CGSize {
    CGSize(width: width, height: expanded ? 244 : 94)
  }

  init(
    model: SnowHome, expanded: Bool, expand: @escaping () -> Void = {},
    open: @escaping (SnowPage) -> Void = { _ in }, reserveDetails: Bool = false
  ) {
    self.model = model
    self.expanded = expanded
    self.expand = expand
    self.reserveDetails = reserveDetails
    self.open = open
  }

  private let accent = LinearGradient(
    colors: [Studio.ice, Studio.berry], startPoint: .topLeading, endPoint: .bottomTrailing)
  private var disclosure: String { expanded ? "Show fewer controls" : "Show all snow controls" }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Button(action: expand) {
          Studio.art("SendSnow", 50)
            .saturation(model.paused ? 0.2 : 1)
            .shadow(color: Studio.ice.opacity(model.paused ? 0 : 0.24), radius: 8)
            .contentShape(Rectangle())
        }.accessibilityLabel(disclosure)
        VStack(spacing: 7) {
          Button(action: expand) {
            HStack {
              Text(model.paused ? "Snow paused" : "Snowfall")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
              Spacer()
              Text(model.cityOverride ? "Auto" : "\(model.intensityPercent)%")
                .monospacedDigit().foregroundStyle(Studio.frost)
            }.contentShape(Rectangle())
          }.help(disclosure)
          if model.cityOverride {
            Button {
              open(.settings)
            } label: {
              Label("City weather", systemImage: "cloud.snow.fill")
                .frame(maxWidth: .infinity).frame(height: 28)
                .background(.white.opacity(0.1), in: Capsule())
            }
          } else {
            SnowSlider(value: $model.intensityPercent).frame(height: 28)
          }
        }
        Button {
          model.paused.toggle()
        } label: {
          Image(systemName: model.paused ? "play.fill" : "pause.fill")
            .font(.system(size: 14, weight: .bold)).frame(width: 40, height: 40)
            .background(.white.opacity(0.14), in: Circle())
        }
        .help(model.paused ? "Resume snow" : "Pause snow")
        .accessibilityLabel(model.paused ? "Resume snow" : "Pause snow")
        Button(action: expand) {
          Image(systemName: "chevron.down")
            .font(.system(size: 15, weight: .bold))
            .rotationEffect(.degrees(expanded ? 180 : 0))
            .animation(reduce ? nil : .easeInOut(duration: 0.19), value: expanded)
            .frame(width: 40, height: 40).foregroundStyle(Studio.plum).background(
              Studio.ice, in: Circle())
        }.help(disclosure).accessibilityLabel(disclosure)
      }.frame(height: 94)
      if expanded || reserveDetails {
        VStack(spacing: 0) {
          options
          HStack(spacing: 10) {
            Button {
              open(.snow)
            } label: {
              Label("Open SendSnow", systemImage: "arrow.up.right")
                .frame(maxWidth: .infinity).frame(height: 34)
                .foregroundStyle(Studio.plum).background(accent, in: Capsule())
            }
            Button {
              open(.settings)
            } label: {
              Label("Settings", systemImage: "gearshape.fill")
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(.white.opacity(0.13), in: Capsule())
            }
          }.padding(.top, 10)
        }.accessibilityHidden(!expanded).allowsHitTesting(expanded)
      }
    }
    .padding(.horizontal, 20)
    .frame(
      width: Self.width, height: Self.size(expanded: expanded || reserveDetails).height,
      alignment: .top
    )
    .background(.black, in: NotchOutline())
    .font(.system(size: 13, weight: .medium, design: .rounded))
    .foregroundStyle(.white)
    .buttonStyle(NotchPress())
    .snowFocusStyle()
    .environment(\.colorScheme, .dark)
  }

  private var options: some View {
    VStack(spacing: 0) {
      HStack {
        Label("Snow over apps", systemImage: "macwindow.on.rectangle")
        Spacer()
        Toggle("Snow over apps", isOn: $model.overApps).labelsHidden()
      }.frame(height: 44)
      Divider()
      HStack {
        Label("Snowdrifts", systemImage: "mountain.2.fill")
        Spacer()
        Toggle("Snowdrifts", isOn: $model.piles).labelsHidden().disabled(!model.overApps)
      }.frame(height: 43)
    }
    .toggleStyle(.switch).tint(Studio.berry)
    .padding(.horizontal, 14)
    .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}
