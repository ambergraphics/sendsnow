import Foundation

let suites = [UUID().uuidString, UUID().uuidString]
let prefs = suites.map { UserDefaults(suiteName: $0)! }
defer {
  for (index, id) in suites.enumerated() { prefs[index].removePersistentDomain(forName: id) }
}
let a = SnowHome(prefs[0])
let b = SnowHome(prefs[1])
func wait(_ label: String, _ ready: () -> Bool) {
  let limit = Date().addingTimeInterval(18)
  while !ready() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.08)) }
  if !ready() {
    print("FAIL", label, a.status, b.status)
    exit(1)
  }
  print("PASS", label)
}
a.name = "North"
b.name = "South"
a.discover()
b.discover()
wait("two independent WSS sessions") { a.connected && b.connected }
a.add(a.code)
precondition(a.status.contains("valid"))
a.add(b.code)
wait("friend request") { b.requests.count == 1 }
b.respond(b.requests[0], accept: false)
wait("declined") { a.status.contains("declined") && a.friends.isEmpty && b.friends.isEmpty }
b.openPairing()
wait("six-digit code registered") { b.shortCode != nil }
let oldPin = b.shortCode!
b.refreshPairing()
wait("replacement code registered") { b.shortCode != nil && b.shortCode != oldPin }
a.add(oldPin)
wait("previous code does not resolve") { !a.findingFriend && a.status.hasPrefix("No match") }
precondition(b.requests.isEmpty)
a.add(b.shortCode!)
wait("request from the six-digit code") { b.requests.count == 1 }
b.respond(b.requests[0], accept: true)
wait("accepted") { a.friends.first?.online == true && b.friends.first?.online == true }
b.closePairing()
precondition(b.shortCode == nil)
precondition(!a.sharingMaple && !b.sharingMaple)
a.shareMaple(with: b.id)
wait("only the chosen friend sees the invitation to share Maple") {
  b.chosenBy.contains(a.id)
}
precondition(!a.sharingMaple && !b.sharingMaple)
b.shareMaple(with: a.id)
wait("both opted into shared meals") { a.sharingMaple && b.sharingMaple }
var meals = 0
b.showMeal = { meals += 1 }
a.feed()
a.feed()
wait("one shared meal, even on a double click") {
  b.fedBy == a.id && meals == 1 && a.mealCount == 1 && b.mealCount == 1
}
precondition(b.history.isEmpty && b.unread == 0 && a.fedBy == nil)
var got = false
b.arrival = { sender, note, pet in got = sender == "North" && note == "Snow ❄️" && pet == "Maple" }
a.note = "Snow ❄️"
a.pet = "Maple"
a.send()
wait("snowball + note + pet + acknowledgement") { got && a.status.hasPrefix("Delivered") }
b.send()
wait("return throw") { a.history.count == 1 }
b.disconnect()
precondition(!b.sharingMaple)
let arrivedWhileOffline = b.history.count
b.arrival = { _, _, _ in preconditionFailure("An offline snowball played on the desktop") }
a.note = "For later"
a.send()
wait("offline snowball accepted by relay") { a.status.hasPrefix("Queued") }
a.disconnect()
precondition(b.history.count == arrivedWhileOffline)
let restored = SnowHome(prefs[1])
precondition(restored.partnerID == a.id && restored.fedBy == a.id && restored.fedAt != nil)
precondition(restored.manuallyOffline && restored.history.count == arrivedWhileOffline)
precondition(
  restored.code == b.code && restored.friends.first?.id == a.id
    && restored.friends.first?.online == false)
print("PASS identity + offline contacts restored")
b.discover()
wait("offline snowball recovered after sender disconnected") {
  b.history.count == arrivedWhileOffline + 1
}
precondition(b.history[0].text == "For later" && b.history[0].missed)
let reloaded = SnowHome(prefs[1])
precondition(!reloaded.manuallyOffline && reloaded.history[0].missed)
a.discover()
wait("reconnect") { b.friends.first?.online == true }
wait("mutual care restored") { a.sharingMaple && b.sharingMaple }
b.shareMaple(with: nil)
wait("stop sharing and clear previous partner’s meal") {
  !a.sharingMaple && !b.sharingMaple && b.fedBy == nil && b.fedAt == nil
}
a.remove(a.friends[0])
wait("removal") { b.friends.isEmpty }
precondition(a.partnerID == nil && a.chosenBy.isEmpty && b.chosenBy.isEmpty)
a.disconnect()
b.disconnect()
