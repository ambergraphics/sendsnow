import Cocoa
import Combine
import CryptoKit

struct SnowFriend: Identifiable, Codable, Equatable {
  let id: String
  var name: String
  var online: Bool
}

enum SnowPage: String, CaseIterable {
  case snow = "Snowfall"
  case send = "Snow mail"
  case friends = "Friends"
  case pets = "Maple"
  case history = "Inbox"
  case settings = "Settings"
  var artwork: String {
    switch self {
    case .snow: return "Frostman"
    case .send: return "Love"
    case .friends: return "Pair"
    case .pets: return "Maple"
    case .history: return "Letter"
    case .settings: return "Gear"
    }
  }
}

struct ReceivedSnow: Identifiable, Codable {
  let id: UUID
  let sender: SnowFriend
  let text: String
  let pet: String
  let date: Date
  var missed = false
}

private struct Letter: Codable {
  var type: String
  var name: String
  var token: String
  var note: String
  var pet: String
  var stamp = Date()
  var id = UUID()
  var reply: UUID?
  var care: Bool?
}

private struct PairKnock: Codable {
  let peer: String
  let id: UUID
}

extension Data {
  fileprivate var code: String {
    base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(
      of: "/", with: "_"
    ).replacingOccurrences(of: "=", with: "")
  }
  fileprivate init?(code: String) {
    self.init(
      base64Encoded: code.replacingOccurrences(of: "-", with: "+").replacingOccurrences(
        of: "_", with: "/") + String(repeating: "=", count: (4 - code.count % 4) % 4))
  }
}

final class SnowHome: ObservableObject {
  @Published var name: String { didSet { prefs.set(String(name.prefix(20)), forKey: "nickname") } }
  @Published var pet: String {
    didSet {
      prefs.set(pet, forKey: "pet")
      if pet != oldValue { updatePet() }
    }
  }
  @Published var friends: [SnowFriend] {
    didSet { prefs.set(try? JSONEncoder().encode(friends), forKey: "friends") }
  }
  @Published var selected: String?
  @Published var requests: [SnowFriend] = []
  @Published var note = ""
  @Published var status = ""
  @Published var page: SnowPage = .snow
  @Published var history: [ReceivedSnow] = [] {
    didSet { prefs.set(try? JSONEncoder().encode(history), forKey: "snowHistory") }
  }
  @Published var unread = 0 { didSet { prefs.set(unread, forKey: "snowUnread") } }
  @Published var cityOverride = false
  @Published var cityStatus = "Off"
  @Published var currentCity = ""
  @Published var flags: [String: Bool] = [:]
  var setFlag: (String, Bool) -> Void = { _, _ in }
  var wind: () -> Void = {}
  var prepareScoop: () -> Void = {}
  var clear: () -> Void = {}
  var city: (String) -> Void = { _ in }
  var wallpaper: (Int) -> Void = { _ in }
  @Published private(set) var flight: UUID?
  @Published private(set) var delivered: UUID?
  @Published private(set) var queued: UUID?
  @Published private(set) var manuallyOffline: Bool
  @Published private(set) var trial: UUID?
  @Published var discovering = false
  @Published var connected = false
  @Published private(set) var shortCode: String?
  @Published private(set) var preparingCode = false
  @Published private(set) var findingFriend = false
  @Published var paused = false { didSet { if paused != oldValue { settings() } } }
  @Published var intensityPercent: Int { didSet { if intensityPercent != oldValue { adjust() } } }
  @Published var overApps: Bool { didSet { if overApps != oldValue { settings() } } }
  var adjust: () -> Void = {}
  @Published var piles: Bool { didSet { if piles != oldValue { settings() } } }
  @Published var economy: Bool { didSet { if economy != oldValue { settings() } } }
  var settings: () -> Void = {}
  var updatePet: () -> Void = {}
  var showMeal: () -> Void = {}
  var showPlay: () -> Void = {}
  var showPetting: () -> Void = {}
  @Published private(set) var playCount = 0
  @Published private(set) var mealCount = 0
  @Published private(set) var eating = false
  @Published private(set) var fedAt: Date?
  @Published private(set) var fedBy: String?
  @Published private(set) var partnerID: String?
  @Published private(set) var chosenBy = Set<String>()
  var partner: SnowFriend? { friends.first { $0.id == partnerID } }
  var sharingMaple: Bool {
    guard let partner else { return false }
    return connected && partner.online && chosenBy.contains(partner.id)
  }
  var buildMan: () -> Void = {}
  var arrival: (String, String, String) -> Void = { _, _, _ in }
  var localTrial: ((String, String) -> Void)?
  private let prefs: UserDefaults
  private let key: Curve25519.KeyAgreement.PrivateKey
  private let token: String
  private let relay = SnowRelay()
  private var lastSeen: [String: Date] = [:]
  private var invited: [String: Date] = [:]
  private var seen: [UUID: Date] = [:]
  private struct OutgoingSnow {
    let id: UUID
    let peer: String
    let draft: String?
    let complete: ((Bool, String) -> Void)?
    var queuedAtRelay = false
  }
  private var pending: OutgoingSnow?
  private var reconnectedAt = Date.distantPast
  private var pulse: Timer?
  private var lastBall: [String: Date] = [:]
  private var pairCode: String?
  private var pairExpires: Date?
  private var pairTimer: Timer?
  private var pairingOpen = false
  private var offers: [String: (id: UUID, date: Date)] = [:]
  private var lookupID: UUID?
  private var matches: [String: UUID] = [:]
  var id: String { key.publicKey.rawRepresentation.code }
  var code: String { id + token }
  init(_ defaults: UserDefaults = .standard) {
    prefs = defaults
    name = defaults.string(forKey: "nickname") ?? "Snow friend"
    manuallyOffline = defaults.bool(forKey: "snowManuallyOffline")
    // Keep an explicit opt-out. Migrate any previously chosen pet to Maple.
    let initialPet = defaults.string(forKey: "pet") == "" ? "" : "Maple"
    pet = initialPet
    defaults.set(initialPet, forKey: "pet")
    let preset = [20, 50, 100][min(2, max(0, defaults.integer(forKey: "density")))]
    intensityPercent = min(
      100, max(0, defaults.object(forKey: "intensityPercent") as? Int ?? preset))
    overApps = defaults.object(forKey: "overApps") as? Bool ?? true
    piles = defaults.bool(forKey: "piles")
    economy = defaults.bool(forKey: "economy")
    key =
      (try? Curve25519.KeyAgreement.PrivateKey(
        rawRepresentation: defaults.data(forKey: "snowKey") ?? Data()))
      ?? Curve25519.KeyAgreement.PrivateKey()
    defaults.set(key.rawRepresentation, forKey: "snowKey")
    token =
      defaults.string(forKey: "inviteToken")
      ?? Data(SHA256.hash(data: Data(UUID().uuidString.utf8)).prefix(16)).code
    defaults.set(token, forKey: "inviteToken")
    friends =
      ((try? JSONDecoder().decode(
        [SnowFriend].self, from: defaults.data(forKey: "friends") ?? Data())) ?? []).map {
        SnowFriend(id: $0.id, name: $0.name, online: false)
      }
    selected = friends.first?.id
    partnerID = friends.first { $0.id == defaults.string(forKey: "maplePartner") }?.id
    fedAt = defaults.object(forKey: "mapleFedAt") as? Date
    fedBy = defaults.string(forKey: "mapleFedBy")
    history = (try? JSONDecoder().decode(
      [ReceivedSnow].self, from: defaults.data(forKey: "snowHistory") ?? Data())) ?? []
    unread = min(history.count, defaults.integer(forKey: "snowUnread"))
    relay.changed = { [weak self] ready in
      guard let self else { return }
      self.connected = ready
      self.status = ready ? "Connected. Your friends can send you snow." : "Trying to reconnect…"
      if ready {
        self.reconnectedAt = Date()
        self.checkIn()
        if self.pairingOpen { self.listenForPairing() }
      } else {
        self.resetPresence()
        self.shortCode = nil
        self.preparingCode = false
        self.clearLookup()
        self.offers.removeAll()
      }
    }
    relay.received = { [weak self] in self?.receive($0) }
    relay.pairingChanged = { [weak self] accepted in
      guard let self, self.pairingOpen else { return }
      self.preparingCode = false
      self.shortCode = accepted ? self.pairCode : nil
      if !accepted { self.status = "Couldn’t open a friend code. Try a new code." }
    }
    relay.pairingReceived = { [weak self] in self?.receiveKnock($0) }
  }
  func discover() {
    guard !discovering else { return }
    manuallyOffline = false
    discovering = true
    prefs.set(false, forKey: "snowManuallyOffline")
    status = "Connecting…"
    let sessionKey = key.rawRepresentation + Data("SendSnow / delivery session v1".utf8)
    let sessionID = SHA256.hash(data: sessionKey).prefix(11).map { String(format: "%02x", $0) }.joined()
    relay.start(id, sessionID: sessionID)
    pulse = Timer.scheduledTimer(withTimeInterval: 25, repeats: true) { [weak self] _ in
      self?.checkIn()
    }
  }
  func disconnect() {
    if let sent = pending {
      let label = friends.first { $0.id == sent.peer }?.name ?? "your friend"
      finishPending(for: label)
    }
    closePairing()
    clearLookup()
    for friend in friends { post("away", to: friend.id) }
    manuallyOffline = true
    prefs.set(true, forKey: "snowManuallyOffline")
    discovering = false
    connected = false
    pulse?.invalidate()
    relay.stop(gracefully: true)
    resetPresence()
    status = "Offline. Your friends are saved."
  }
  private func resetPresence() {
    lastSeen.removeAll()
    chosenBy.removeAll()
    friends = friends.map { SnowFriend(id: $0.id, name: $0.name, online: false) }
  }
  private func checkIn() {
    for f in friends {
      if f.online && (lastSeen[f.id] ?? .distantPast).timeIntervalSinceNow < -55 {
        chosenBy.remove(f.id)
        if let i = friends.firstIndex(where: { $0.id == f.id }) { friends[i].online = false }
      }
      post("ping", to: f.id)
    }
  }
  func copyCode() {
    status = writeFriendCode() ? "Code copied. Share it privately with a friend."
      : "Couldn’t copy your friend code."
  }
  func writeFriendCode(to pasteboard: NSPasteboard = .general) -> Bool {
    pasteboard.clearContents()
    return pasteboard.setString(code, forType: .string)
  }
  func openPairing() {
    guard !pairingOpen else { return }
    pairingOpen = true
    if connected { listenForPairing() }
  }

  func closePairing() {
    pairingOpen = false
    expirePairing()
  }

  func refreshPairing() {
    guard connected && pairingOpen else { return }
    let previous = pairCode
    expirePairing()
    listenForPairing(excluding: previous)
  }

  private func expirePairing() {
    pairTimer?.invalidate()
    pairTimer = nil
    pairCode = nil
    pairExpires = nil
    shortCode = nil
    preparingCode = false
    offers.removeAll()
    relay.listenForPairing(nil)
  }

  private func listenForPairing(excluding previous: String? = nil) {
    if let code = pairCode, pairExpires.map({ $0 > Date() }) == true {
      preparingCode = true
      relay.listenForPairing(code)
      return
    }
    var code: String
    repeat { code = String(format: "%06d", Int.random(in: 0...999_999)) }
      while code == previous
    pairCode = code
    pairExpires = Date().addingTimeInterval(300)
    preparingCode = true
    relay.listenForPairing(code)
    pairTimer?.invalidate()
    let timer = Timer(timeInterval: 300, repeats: false) { [weak self] _ in
      self?.expirePairing()
    }
    pairTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }

  @discardableResult
  func copyShortCode(to pasteboard: NSPasteboard = .general) -> Bool {
    guard let shortCode, pairExpires.map({ $0 > Date() }) == true else { return false }
    pasteboard.clearContents()
    return pasteboard.setString(shortCode, forType: .string)
  }

  private func receiveKnock(_ data: Data) {
    guard shortCode != nil, let expires = pairExpires, expires > Date(), data.count <= 192,
      let knock = try? JSONDecoder().decode(PairKnock.self, from: data),
      knock.peer.utf8.count == 43, knock.peer != id, Data(code: knock.peer)?.code == knock.peer
    else { return }
    offers = offers.filter { $0.value.date.timeIntervalSinceNow > -15 }
    guard offers.count < 8, offers[knock.peer] == nil, requests.count < 20,
      session(knock.peer, from: id) != nil
    else { return }
    let offer = UUID()
    offers[knock.peer] = (offer, Date())
    post("pair-offer", to: knock.peer, id: offer, reply: knock.id)
  }

  private func findFriend(code: String) {
    guard !findingFriend else { return }
    guard code != shortCode else {
      status = "Enter your friend’s code."
      return
    }
    let request = UUID()
    guard let data = try? JSONEncoder().encode(PairKnock(peer: id, id: request)) else { return }
    lookupID = request
    findingFriend = true
    status = "Looking for your friend…"
    relay.publish(data, to: "pin:" + code)
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
      guard let self, self.lookupID == request else { return }
      self.finishLookup()
    }
  }

  private func clearLookup() {
    lookupID = nil
    matches.removeAll()
    findingFriend = false
  }

  private func finishLookup() {
    let result = matches
    clearLookup()
    if result.count == 1, let (peer, offer) = result.first {
      invite(peer, reply: offer)
    } else {
      status = result.isEmpty ? "No match. Ask your friend to open Add a friend and check the code."
        : "More than one match. Ask your friend to make a new code."
    }
  }

  func add(_ raw: String) {
    let c = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let target = String(c.prefix(43))
    guard connected else {
      status = "Connect first."
      return
    }
    let digits = c.filter { !$0.isWhitespace }
    if digits.utf8.count == 6, digits.utf8.allSatisfy({ (48...57).contains($0) }) {
      findFriend(code: digits)
      return
    }
    guard c.utf8.count == 65, Data(code: target)?.code == target,
      Data(code: String(c.suffix(22)))?.count == 16, target != id, session(target, from: id) != nil
    else {
      status = "Enter a valid friend code."
      return
    }
    invite(target, token: String(c.suffix(22)))
  }
  private func invite(_ target: String, token: String = "", reply: UUID? = nil) {
    guard !friends.contains(where: { $0.id == target }) else {
      status = "Already friends!"
      selected = target
      return
    }
    invited[target] = Date()
    post("invite", to: target, token: token, reply: reply)
    status = "Request sent. Keep both apps online until your friend accepts."
  }
  func respond(_ f: SnowFriend, accept: Bool) {
    guard connected, requests.contains(where: { $0.id == f.id }) else {
      status = "Reconnect to reply."
      return
    }
    requests.removeAll { $0.id == f.id }
    if accept { save(f) }
    post(accept ? "accept" : "decline", to: f.id)
    status = accept ? "You and \(f.name) are friends!" : "Request declined."
  }
  private func save(_ friend: SnowFriend) {
    lastSeen[friend.id] = Date()
    if !friends.contains(where: { $0.id == friend.id }) { friends.append(friend) }
    requests.removeAll { $0.id == friend.id }
    invited.removeValue(forKey: friend.id)
    selected = friend.id
  }
  func remove(_ f: SnowFriend) {
    post("remove", to: f.id)
    forget(f.id)
    status = "Friend removed."
  }
  private func forget(_ target: String) {
    chosenBy.remove(target)
    friends.removeAll { $0.id == target }
    if partnerID == target { shareMaple(with: nil) }
    if selected == target { selected = friends.first?.id }
    invited.removeValue(forKey: target)
  }
  // Only a mutually chosen pair shares meals. The recipient of a snowball
  // and a partner caring for Maple are separate choices.
  func shareMaple(with peer: String?) {
    guard partnerID != peer, peer == nil || friends.contains(where: { $0.id == peer }) else {
      return
    }
    let previous = partnerID
    partnerID = peer
    prefs.set(peer, forKey: "maplePartner")
    if fedBy != nil {
      fedAt = nil
      fedBy = nil
      prefs.removeObject(forKey: "mapleFedAt")
      prefs.removeObject(forKey: "mapleFedBy")
    }
    if let previous, friends.contains(where: { $0.id == previous }) { post("ping", to: previous) }
    if let peer { post("ping", to: peer) }
  }
  func play() {
    guard !eating else { return }
    playCount += 1
    showPlay()
  }
  func petMaple() {
    guard !eating else { return }
    showPetting()
  }
  func feed() {
    guard !eating else { return }
    recordMeal(from: nil)
    if sharingMaple, let partnerID { post("meal", to: partnerID) }
  }
  private func recordMeal(from peer: String?) {
    guard !eating else { return }
    fedBy = peer
    fedAt = Date()
    prefs.set(peer, forKey: "mapleFedBy")
    prefs.set(fedAt, forKey: "mapleFedAt")
    eating = true
    mealCount += 1
    showMeal()
    DispatchQueue.main.asyncAfter(deadline: .now() + MapleMotion.meal.duration) { [weak self] in
      self?.eating = false
    }
  }
  func preview() {
    if paused { paused = false }
    trial = UUID()
    if let localTrial {
      localTrial(clean(note, 120), pet)
    } else {
      arrival("Preview", clean(note, 120), pet)
    }
    status = "Preview on your Mac only."
  }
  func send() {
    _ = sendSnowball(to: selected, note: note, clearDraft: true)
  }

  @discardableResult
  func sendSnowball(
    to target: String?, note: String, clearDraft: Bool = false,
    complete: ((Bool, String) -> Void)? = nil
  ) -> UUID? {
    guard connected else {
      status = "Go online to send a snowball."
      return nil
    }
    guard let target, let friend = friends.first(where: { $0.id == target }) else {
      status = "Select a friend."
      return nil
    }
    guard pending == nil else {
      status = "Waiting for delivery…"
      return nil
    }
    let text = clean(note, 120)
    guard text.utf8.count <= 800 else {
      status = "Try a shorter note."
      return nil
    }
    let ticket = UUID()
    pending = OutgoingSnow(id: ticket, peer: target, draft: clearDraft ? note : nil, complete: complete)
    delivered = nil
    queued = nil
    flight = ticket
    status = "Flying to \(friend.name)…"
    let sent = post("snow", to: target, text: text, id: ticket) { [weak self] in
      guard let self, self.pending?.id == ticket else { return }
      self.pending?.queuedAtRelay = true
      if !friend.online { self.finishPending(for: friend.name) }
    }
    if !sent {
      finishPending(for: friend.name)
      return nil
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
      guard let self, self.pending?.id == ticket else { return }
      self.finishPending(for: friend.name)
    }
    return ticket
  }

  private func finishPending(for name: String) {
    if pending?.queuedAtRelay == true {
      finishSend(success: true, isQueued: true, status: "Queued for \(name).")
    } else {
      finishSend(success: false, status: "Delivery unconfirmed. Your note is still here.")
    }
  }

  private func finishSend(success: Bool, isQueued: Bool = false, status text: String) {
    guard let sent = pending else { return }
    pending = nil
    flight = nil
    status = text
    if success {
      if isQueued { queued = sent.id } else { delivered = sent.id }
      if let draft = sent.draft, note == draft && selected == sent.peer { note = "" }
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { [weak self] in
        if self?.delivered == sent.id { self?.delivered = nil }
        if self?.queued == sent.id { self?.queued = nil }
      }
    }
    sent.complete?(success, text)
  }

  private func clean(_ s: String, _ n: Int) -> String {
    String(s.prefix(n)).components(separatedBy: .controlCharacters).joined(separator: " ")
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
  // Distinct keys per direction prevent a reflected packet from being accepted.
  private func session(_ peer: String, from sender: String) -> SymmetricKey? {
    guard let bytes = Data(code: peer),
      let pub = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: bytes),
      let secret = try? key.sharedSecretFromKeyAgreement(with: pub)
    else { return nil }
    return secret.hkdfDerivedSymmetricKey(
      using: SHA256.self, salt: Data("SendSnow/v1".utf8), sharedInfo: Data(sender.utf8),
      outputByteCount: 32)
  }
  @discardableResult private func post(
    _ type: String, to peer: String, token: String = "", text: String = "",
    id ticket: UUID = UUID(), reply: UUID? = nil, confirmed: (() -> Void)? = nil
  ) -> Bool {
    guard connected, let k = session(peer, from: id) else { return false }
    let letter = Letter(
      type: type, name: clean(name, 20), token: token, note: text, pet: type == "snow" ? pet : "",
      id: ticket,
      reply: reply, care: (type == "ping" || type == "pong") && partnerID == peer ? true : nil)
    guard let plain = try? JSONEncoder().encode(letter),
      let box = try? ChaChaPoly.seal(plain, using: k)
    else { return false }
    relay.publish(key.publicKey.rawRepresentation + box.combined, to: peer, confirmed: confirmed)
    return true
  }
  private func receive(_ data: Data) {
    guard data.count > 60 else { return }
    let peer = Data(data.prefix(32)).code
    guard peer != id, let k = session(peer, from: peer),
      let box = try? ChaChaPoly.SealedBox(combined: Data(data.dropFirst(32))),
      let plain = try? ChaChaPoly.open(box, using: k),
      let msg = try? JSONDecoder().decode(Letter.self, from: plain)
    else { return }
    let age = Date().timeIntervalSince(msg.stamp)
    guard age > -90, age < (msg.type == "snow" ? 86_400 : 90) else { return }
    if msg.type == "snow" {
      receiveSnow(msg, from: peer)
      return
    }
    guard seen[msg.id] == nil else { return }
    seen = seen.filter { $0.value.timeIntervalSinceNow > -180 }
    guard seen.count < 1500 else { return }
    seen[msg.id] = Date()
    let label = clean(msg.name, 20)
    let f = SnowFriend(id: peer, name: label.isEmpty ? "Snow friend" : label, online: true)
    if msg.type == "pair-offer", let request = lookupID, msg.reply == request {
      if matches.isEmpty {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
          guard let self, self.lookupID == request else { return }
          self.finishLookup()
        }
      }
      if matches.count < 2 { matches[peer] = msg.id }
      return
    }
    if msg.type == "invite" {
      let shortInvite = msg.reply.map { reply in
        offers[peer]?.id == reply && (offers[peer]?.date.timeIntervalSinceNow ?? -16) > -15
      } ?? false
      guard msg.token == token || shortInvite else { return }
      if shortInvite { offers.removeValue(forKey: peer) }
      if friends.contains(where: { $0.id == peer }) {
        post("accept", to: peer)
      } else if requests.count < 20 && !requests.contains(where: { $0.id == peer }) {
        requests.append(f)
        status = "\(f.name) wants to be friends."
      }
      return
    }
    if ["accept", "decline"].contains(msg.type), let date = invited.removeValue(forKey: peer),
      date.timeIntervalSinceNow > -600
    {
      if msg.type == "accept" {
        save(f)
        status = "You're friends with \(f.name)!"
      } else {
        status = "Friend request declined."
      }
      return
    }
    guard let i = friends.firstIndex(where: { $0.id == peer }) else { return }
    if msg.type == "away" {
      guard msg.stamp >= reconnectedAt else { return }
      lastSeen.removeValue(forKey: peer)
      chosenBy.remove(peer)
      if friends[i].online { friends[i].online = false }
      return
    }
    lastSeen[peer] = Date()
    if friends[i] != f { friends[i] = f }
    switch msg.type {
    case "ping", "pong":
      if msg.care == true {
        if !chosenBy.contains(peer) { chosenBy.insert(peer) }
      } else if chosenBy.contains(peer) {
        chosenBy.remove(peer)
      }
      if msg.type == "ping" { post("pong", to: peer) }
    case "meal":
      guard peer == partnerID, sharingMaple else { return }
      recordMeal(from: peer)
    case "remove": forget(peer)
    case "ack":
      guard let ticket = msg.reply, pending?.id == ticket, pending?.peer == peer else { return }
      finishSend(success: true, status: "Delivered to \(f.name)!")
    default: break
    }
  }

  private func receiveSnow(_ letter: Letter, from peer: String) {
    guard let i = friends.firstIndex(where: { $0.id == peer }) else { return }
    if history.contains(where: { $0.id == letter.id && $0.sender.id == peer }) {
      post("ack", to: peer, reply: letter.id)
      return
    }
    let missed = letter.stamp < reconnectedAt
    let label = clean(letter.name, 20)
    if !missed {
      lastSeen[peer] = Date()
      let friend = SnowFriend(id: peer, name: label.isEmpty ? "Snow friend" : label, online: true)
      if friends[i] != friend { friends[i] = friend }
    }
    let text = clean(letter.note, 120)
    let visitor = letter.pet == "Maple" ? "Maple" : ""
    let gift = ReceivedSnow(
      id: letter.id, sender: friends[i], text: text, pet: visitor, date: letter.stamp, missed: missed)
    history = Array(([gift] + history).sorted { $0.date > $1.date }.prefix(100))
    if missed || page != .history || NSApp?.isActive != true { unread = min(100, unread + 1) }
    status = missed ? "Missed snowball from \(gift.sender.name)." : "Snowball from \(gift.sender.name)!"
    if !missed, !paused, (lastBall[peer] ?? .distantPast).timeIntervalSinceNow < -1 {
      lastBall[peer] = Date()
      arrival(gift.sender.name, text, visitor)
    }
    post("ack", to: peer, reply: letter.id)
  }
}
