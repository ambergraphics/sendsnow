import Cocoa

// Exercise profile reload without persisting keys, codes or mail to disk.
final class DisposableDefaults: UserDefaults, @unchecked Sendable {
  private var values: [String: Any] = [:]
  override func set(_ value: Any?, forKey key: String) { values[key] = value }
  override func set(_ value: Bool, forKey key: String) { values[key] = value }
  override func set(_ value: Int, forKey key: String) { values[key] = value }
  override func object(forKey key: String) -> Any? { values[key] }
  override func string(forKey key: String) -> String? { values[key] as? String }
  override func data(forKey key: String) -> Data? { values[key] as? Data }
  override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
  override func integer(forKey key: String) -> Int { values[key] as? Int ?? 0 }
  override func removeObject(forKey key: String) { values.removeValue(forKey: key) }
}

func fail(_ label: String) -> Never {
  FileHandle.standardError.write(Data("FAIL Swift: \(label)\n".utf8))
  exit(1)
}

func wait(_ label: String, timeout: Double = 20, until ready: () -> Bool) {
  let end = ProcessInfo.processInfo.systemUptime + timeout
  while !ready() {
    guard ProcessInfo.processInfo.systemUptime < end else { fail("timeout waiting for \(label)") }
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
  }
  FileHandle.standardError.write(Data("PASS Swift: \(label)\n".utf8))
}

func signal(_ label: String) {
  FileHandle.standardOutput.write(Data("\(label)\n".utf8))
}

func expectSignal(_ label: String) {
  guard readLine() == label else { fail("missing barrier: \(label)") }
}

// The runner redirects stdin and stdout to private pipes. Only the two disposable
// invitations and test barriers use these pipes. All app traffic goes over WSS.
guard isatty(STDOUT_FILENO) == 0, let line = readLine() else {
  fail("launch via Tests/windows-interop.sh")
}
let windowsIdentity = line.split(separator: " ")
guard windowsIdentity.count == 2, windowsIdentity[0].utf8.count == 6,
  windowsIdentity[1].utf8.count == 43
else { fail("Windows pairing identity") }
let peer = String(windowsIdentity[1])
let prefs = DisposableDefaults(suiteName: UUID().uuidString)!
let home = SnowHome(prefs)
home.name = "Mac North"
home.discover()
wait("WSS connection", timeout: 40) { home.connected }
home.openPairing()
wait("six-digit code is subscribed") { home.shortCode != nil }
guard let pin = home.shortCode, pin.utf8.count == 6,
  pin.utf8.allSatisfy({ (48...57).contains($0) })
else { fail("Mac short code") }
let pasteboard = NSPasteboard.withUniqueName()
guard home.copyShortCode(to: pasteboard), pasteboard.string(forType: .string) == pin
else { fail("Mac copies the exact six digits") }
pasteboard.releaseGlobally()
FileHandle.standardOutput.write(Data("\(pin) \(home.id)\n".utf8))
let windowsCode = String(windowsIdentity[0])
home.add(String(windowsCode.prefix(3)) + " " + windowsCode.suffix(3))
wait("Windows declined the first invitation") {
  home.status.contains("declined") && home.friends.isEmpty
}
signal("declined")
wait("Windows invited Mac by code") { home.requests.contains { $0.id == peer && $0.name == "Winter" } }
guard let request = home.requests.first(where: { $0.id == peer }) else { fail("missing request") }
home.closePairing()
guard home.shortCode == nil, !home.preparingCode else { fail("closed pairing still shows a code") }
home.respond(request, accept: true)

var arrivals: [String] = []
home.arrival = { _, note, _ in arrivals.append(note) }
let incoming = "Лови снежок! ❄️"
wait("Windows note in arrival callback and inbox") {
  arrivals == [incoming] && home.history.count == 1 && home.history.first?.text == incoming
    && home.history.first?.sender.id == peer
}

func send(note: String, withMaple: Bool) {
  home.pet = withMaple ? "Maple" : ""
  home.note = note
  home.send()
  guard let ticket = home.flight else { fail("no outgoing ticket") }
  wait(withMaple ? "Windows acknowledged note" : "Windows acknowledged snowball", timeout: 12) {
    home.delivered == ticket && home.flight == nil && home.note.isEmpty
  }
}

home.pet = "Maple"
home.note = "Unsent Snow mail draft"
var completedDesktopLetter = false
guard let desktopTicket = home.sendSnowball(to: peer, note: "И тебе, zima! ❤️", complete: {
  success, _ in completedDesktopLetter = success
}) else { fail("desktop note didn't start") }
wait("Windows acknowledged desktop note without editing Snow mail", timeout: 12) {
  completedDesktopLetter && home.delivered == desktopTicket
    && home.flight == nil && home.note == "Unsent Snow mail draft"
}
let earliest = ProcessInfo.processInfo.systemUptime + 1.2
home.disconnect()
guard !home.connected, home.friends.first?.online == false else { fail("stale Mac presence") }
home.discover()
wait("Mac reconnect and ping/pong", timeout: 40) {
  home.connected && home.friends.first?.id == peer && home.friends.first?.online == true
}
// Respect the app's one-second per-sender cooldown.
while ProcessInfo.processInfo.systemUptime < earliest {
  RunLoop.main.run(until: Date().addingTimeInterval(0.05))
}
send(note: "", withMaple: false)
signal("acknowledged")

expectSignal("windows-offline")
home.name = "Mac North Star"
home.pet = ""
home.note = "For Windows, when you’re back ❤️"
home.send()
guard let queuedTicket = home.flight else { fail("send to offline Windows did not start") }
wait("Windows-offline note accepted by relay", timeout: 15) {
  home.queued == queuedTicket && home.delivered == nil && home.note.isEmpty
}
home.disconnect()
let offlineProfile = SnowHome(prefs)
guard home.manuallyOffline, !home.connected, offlineProfile.manuallyOffline,
  offlineProfile.friends.first?.id == peer
else {
  fail("manual offline and friend persist through Mac profile reload")
}
signal("mac-offline")

expectSignal("windows-offline-with-reply")
guard arrivals == [incoming], home.history.count == 1 else { fail("arrival while Mac was offline") }
home.discover()
let missedNote = "For Mac, when you’re back ❄️"
wait("Mac receives missed Windows note after returning online", timeout: 40) {
  home.connected && home.history.contains { $0.sender.id == peer && $0.text == missedNote && $0.missed }
}
let restored = SnowHome(prefs)
guard restored.id == home.id, restored.name == "Mac North Star",
  restored.history.filter({ $0.text == missedNote && $0.missed }).count == 1,
  restored.unread > 0, arrivals == [incoming]
else { fail("Mac reload missed inbox, with no second overlay") }
signal("mac-inbox-restored")

wait("Windows removed Mac after reconnect", timeout: 65) {
  home.friends.isEmpty && home.selected == nil
}
guard arrivals == [incoming], home.history.count == 2 else { fail("duplicate arrival") }
home.disconnect()
