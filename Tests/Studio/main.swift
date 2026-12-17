import SwiftUI

let app = NSApplication.shared
app.appearance = NSAppearance(named: .darkAqua)
testNotch()
testMaple()
let folder = URL(fileURLWithPath: "build/studio", isDirectory: true)
let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
defaults.register(defaults: ["intensityPercent": 62, "piles": true, "economy": true])
let model = SnowHome(defaults)
model.flags = ["corner": true, "directScoop": true, "notch": true, "motion": true]

// Menu-bar panels must fit the display that received the click. Include a
// stale anchor from another menu bar, an auto-hidden menu and a side Dock.
let mainDisplay = CGRect(x: 0, y: 0, width: 1470, height: 956)
let area = CGRect(x: 0, y: 72, width: 1470, height: 851)
let placement = QuickPlacement(screen: mainDisplay, visible: area, menuHeight: 33)
let button = CGRect(x: 1100, y: 923, width: 32, height: 33)
let panel = placement.frame(anchor: button, pointer: nil)
precondition(panel.size == QuickSnow.size && panel.midX == button.midX && panel.maxY == 917)
for x in [0, 1440] {
  let r = placement.frame(anchor: CGRect(x: x, y: 923, width: 30, height: 33), pointer: nil)
  precondition(r.minX >= 8 && r.maxX <= 1462 && area.contains(r))
}
let secondary = QuickPlacement(
  screen: CGRect(x: -1280, y: -760, width: 1280, height: 760),
  visible: CGRect(x: -1210, y: -760, width: 1210, height: 760), menuHeight: 24)
let left = secondary.frame(anchor: button, pointer: CGPoint(x: -1198, y: -12))
precondition(left.minX == -1202 && left.maxY == -30 && secondary.visible.contains(left))
let small = QuickPlacement(
  screen: CGRect(x: 0, y: 956, width: 800, height: 480),
  visible: CGRect(x: 0, y: 956, width: 800, height: 456), menuHeight: 24)
let short = small.frame(anchor: button, pointer: CGPoint(x: 600, y: 1420))
precondition(small.visible.contains(short) && short.height < QuickSnow.size.height)
precondition(short.midX == 600 && short.minY == 964 && short.maxY == 1406)
print("PASS: quick controls fit menu, notch, Dock, display edges and short screens")
func render<V: View>(_ view: V, _ name: String, _ size: CGSize = Studio.size) {
  let panel = NSHostingView(rootView: view)
  panel.frame = NSRect(origin: .zero, size: size)
  panel.layoutSubtreeIfNeeded()
  let bitmap = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)!
  panel.cacheDisplay(in: panel.bounds, to: bitmap)
  let file = folder.appendingPathComponent(name + ".png")
  try! bitmap.representation(using: .png, properties: [:])!.write(to: file)
  print("PASS:", name, panel.bounds)
}
for page in SnowPage.allCases {
  model.page = page
  render(Home(model: model), page == .pets ? "Maple-page" : page.rawValue)
}
let sampleBuildDate = Date(timeIntervalSince1970: 1_797_410_400)
let aboutBuild = AppBuildInfo(info: [
  "CFBundleShortVersionString": "0.6.5",
  "CFBundleVersion": "15",
  "SendSnowBuiltAt": sampleBuildDate,
])
precondition(aboutBuild.version == "0.6.5" && aboutBuild.build == "15")
precondition(aboutBuild.builtAt == sampleBuildDate && AppBuildInfo(info: nil).builtAt == nil)
let testPasteboard = NSPasteboard.withUniqueName()
precondition(model.writeFriendCode(to: testPasteboard))
precondition(testPasteboard.string(forType: .string) == model.code && model.code.count == 65)
testPasteboard.releaseGlobally()
render(
  StudioAbout(model: model, build: aboutBuild)
    .padding(64).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(StudioBackdrop(page: .settings)).foregroundStyle(.white),
  "Settings-About", CGSize(width: Studio.size.width - 194, height: Studio.size.height))
render(
  FriendCodeCard(code: "042371", preparing: false, copy: { true }, refresh: {})
    .frame(width: 320).padding(25)
    .background(StudioBackdrop(page: .friends)).foregroundStyle(.white),
  "Friends-Code", CGSize(width: 370, height: 190))
print("PASS: About metadata, legacy pasteboard and six-digit friend-code layout")
render(
  QuickSnow(model: model, open: { _ in }, clear: {}, quit: {}), "Quick",
  QuickSnow.size)
for expanded in [false, true] {
  render(
    SnowNotchView(model: model, expanded: expanded), expanded ? "NotchFull" : "Notch",
    SnowNotchView.size(expanded: expanded))
}
let friend = SnowFriend(id: "abcdef", name: "Robin", online: true)
model.connected = true
model.discovering = true
model.friends = [friend]
model.selected = friend.id
model.requests = [
  SnowFriend(id: "HELLO", name: "Someone with an unusually long name", online: true)
]
model.note = String(String(repeating: "A winter wish for you! ", count: 6).prefix(120))
model.pet = "Maple"
model.shareMaple(with: friend.id)
model.feed()
model.history = [
  ReceivedSnow(
    id: UUID(), sender: friend, text: "You, me and hot chocolate tonight?", pet: "Maple",
    date: Date())
]
for page in [SnowPage.send, .friends, .history, .pets] {
  model.page = page
  render(Home(model: model), page.rawValue + "-connected")
}

// Deliver events to the real AppKit tracking surface in an offscreen window.
// No cursor movement or permission to control other apps is required.
func findTrack(_ view: NSView) -> NSView? {
  if view.identifier?.rawValue == "SnowIntensityTrack" { return view }
  for child in view.subviews {
    if let result = findTrack(child) { return result }
  }
  return nil
}
func checkSlider<V: View>(_ view: V, _ size: CGSize, _ name: String) {
  let frame = CGRect(origin: .zero, size: size)
  let host = NSHostingView(rootView: view)
  let panel = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
  panel.contentView = host
  host.frame = frame
  host.layoutSubtreeIfNeeded()
  guard let track = findTrack(host) else { fatalError("Missing slider in \(name)") }
  let width = track.bounds.width
  precondition(width >= 170 && track.bounds.height == 28, "\(name) \(track.bounds)")
  let previous = model.intensityPercent
  func drag(_ action: NSEvent.EventType, _ x: CGFloat, _ value: Int) {
    let point = track.convert(NSPoint(x: x, y: 14), to: nil)
    let event = NSEvent.mouseEvent(
      with: action, location: point, modifierFlags: [], timestamp: 0,
      windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    switch action {
    case .leftMouseDown: track.mouseDown(with: event)
    case .leftMouseDragged: track.mouseDragged(with: event)
    default: track.mouseUp(with: event)
    }
    precondition(
      model.intensityPercent == value, "\(name) expected \(value), got \(model.intensityPercent)")
  }
  drag(.leftMouseDown, 1, 0)
  for value in 0...100 { drag(.leftMouseDragged, 14 + (width - 28) * CGFloat(value) / 100, value) }
  drag(.leftMouseDragged, width + 60, 100)
  drag(.leftMouseDragged, -50, 0)
  drag(.leftMouseUp, width / 2, 50)
  model.intensityPercent = previous
  print("PASS: \(name) slider · all 101 values, out-of-bounds drag and release")
}
model.page = .snow
checkSlider(Home(model: model), Studio.size, "Snowfall")
checkSlider(QuickSnow(model: model, open: { _ in }, clear: {}, quit: {}), QuickSnow.size, "Quick")
for expanded in [false, true] {
  checkSlider(
    SnowNotchView(model: model, expanded: expanded), SnowNotchView.size(expanded: expanded),
    expanded ? "Notch full" : "Notch compact")
}
