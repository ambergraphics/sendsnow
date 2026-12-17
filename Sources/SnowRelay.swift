import CryptoKit
import Foundation

// MQTT 3.1.1 over TLS WebSockets. Resume the private inbox session across reconnects.
final class SnowRelay {
  var changed: (Bool) -> Void = { _ in }
  var received: (Data) -> Void = { _ in }
  var pairingChanged: (Bool) -> Void = { _ in }
  var pairingReceived: (Data) -> Void = { _ in }
  private var socket: URLSessionWebSocketTask?
  private var timer: Timer?
  private var buffer = Data()
  private var inbox = ""
  private var pairTopic: String?
  private var pairSubscription: UInt16?
  private var oldPairTopic: String?
  private var confirmations: [UInt16: () -> Void] = [:]
  private var backlog: [(Data, Data)] = []
  private var nextPacketID: UInt16 = 1
  private var last = Date()
  private var attempts = 0
  private(set) var ready = false
  private func field(_ s: String) -> Data {
    let d = Data(s.utf8)
    return Data([UInt8(d.count >> 8), UInt8(truncatingIfNeeded: d.count)]) + d
  }
  private func topic(_ id: String) -> String {
    "sendsnow/v1/" + SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined()
  }
  func start(_ id: String, sessionID: String) {
    stop()
    identity = id
    self.sessionID = sessionID
    inbox = topic(id)
    let ws = URLSession.shared.webSocketTask(
      with: URL(string: "wss://broker.emqx.io:8084/mqtt")!, protocols: ["mqtt"])
    socket = ws
    ws.maximumMessageSize = 32768
    ws.resume()
    last = Date()
    send(0x10, field("MQTT") + Data([4, 0, 0, 45]) + field(sessionID))
    listen(ws)
    timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
      guard let self else { return }
      if !self.ready || Date().timeIntervalSince(self.last) > 40 {
        self.retry(id)
      } else {
        self.send(0xc0, Data())
      }
    }
  }
  private var identity = ""
  private var sessionID = ""
  func stop(gracefully: Bool = false) {
    timer?.invalidate()
    if let ws = socket {
      if gracefully && ready {
        ws.send(.data(Data([0xe0, 0]))) { _ in
          ws.cancel(with: .normalClosure, reason: nil)
        }
      } else {
        ws.cancel(with: .goingAway, reason: nil)
      }
    }
    socket = nil
    ready = false
    if let pairTopic { oldPairTopic = pairTopic }
    pairTopic = nil
    pairSubscription = nil
    buffer.removeAll()
    backlog.removeAll()
    confirmations.removeAll()
  }
  private func retry(_ id: String) {
    stop()
    changed(false)
    attempts = min(attempts + 1, 5)
    timer = Timer.scheduledTimer(withTimeInterval: Double(1 << attempts), repeats: false) {
      [weak self] _ in
      guard let self else { return }
      self.start(id, sessionID: self.sessionID)
    }
  }
  func publish(_ data: Data, to id: String, confirmed: (() -> Void)? = nil) {
    guard ready else { return }
    let address = field(topic(id))
    if let confirmed {
      let (packet, bytes) = packetID()
      confirmations[packet] = confirmed
      send(0x32, address + bytes + data)
    } else {
      send(0x30, address + data)
    }
  }
  private func packetID() -> (UInt16, Data) {
    repeat { nextPacketID = nextPacketID == .max ? 2 : nextPacketID + 1 }
    while confirmations[nextPacketID] != nil
    return (nextPacketID, Data([UInt8(nextPacketID >> 8), UInt8(truncatingIfNeeded: nextPacketID)]))
  }
  func listenForPairing(_ code: String?) {
    if let current = pairTopic ?? oldPairTopic, ready {
      send(0xa2, packetID().1 + field(current))
      oldPairTopic = nil
    }
    pairTopic = nil
    pairSubscription = nil
    if let code, ready {
      let address = topic("pin:" + code)
      let (id, bytes) = packetID()
      pairTopic = address
      pairSubscription = id
      send(0x82, bytes + field(address) + Data([0]))
    }
  }
  private func send(_ type: UInt8, _ data: Data) {
    var frame = Data([type])
    var n = data.count
    repeat {
      let digit = UInt8(n % 128)
      n /= 128
      frame.append(n == 0 ? digit : digit | 128)
    } while n > 0
    socket?.send(.data(frame + data)) { [weak self, weak ws = socket] error in
      if error != nil {
        DispatchQueue.main.async {
          guard let self, let ws, self.socket === ws else { return }
          self.retry(self.identity)
        }
      }
    }
  }
  private func listen(_ ws: URLSessionWebSocketTask) {
    ws.receive { [weak self] result in
      DispatchQueue.main.async {
        guard let self, self.socket === ws else { return }
        guard case .success(.data(let bytes)) = result else {
          self.retry(self.identity)
          return
        }
        self.buffer.append(bytes)
        while self.buffer.count >= 2 {
          let header = self.buffer.prefix(5).map { $0 }
          var n = 0
          var offset = 1
          repeat {
            if offset == header.count {
              if offset == 5 {
                self.retry(self.identity)
                return
              }
              self.listen(ws)
              return
            }
            n |= Int(header[offset] & 127) << (7 * (offset - 1))
            offset += 1
          } while header[offset - 1] & 128 != 0
          guard n <= 32768 else {
            self.retry(self.identity)
            return
          }
          guard self.buffer.count >= n + offset else { break }
          let body = Data(self.buffer.dropFirst(offset).prefix(n))
          self.buffer.removeFirst(offset + n)
          self.last = Date()
          switch header[0] {
          case 0x20 where body.count == 2 && body[1] == 0:
            self.send(0x82, Data([0, 1]) + self.field(self.inbox) + Data([1]))
          case 0x90 where body.count == 3:
            let id = (UInt16(body[0]) << 8) | UInt16(body[1])
            if id == 1 && body[2] == 1 {
              self.ready = true
              self.attempts = 0
              if let stale = self.oldPairTopic {
                self.send(0xa2, self.packetID().1 + self.field(stale))
                self.oldPairTopic = nil
              }
              self.changed(true)
              let queued = self.backlog
              self.backlog.removeAll()
              for (data, packet) in queued {
                self.received(data)
                self.send(0x40, packet)
              }
            } else if id == self.pairSubscription {
              self.pairSubscription = nil
              if body[2] != 0 { self.pairTopic = nil }
              self.pairingChanged(body[2] == 0)
            }
          case 0x40 where body.count == 2:
            let id = (UInt16(body[0]) << 8) | UInt16(body[1])
            self.confirmations.removeValue(forKey: id)?()
          case let type where type & 0xf0 == 0x30:
            self.deliver(type, body)
          default: break
          }
        }
        self.listen(ws)
      }
    }
  }
  private func deliver(_ type: UInt8, _ body: Data) {
    guard body.count >= 2 else { return }
    let topicEnd = 2 + (Int(body[0]) << 8) + Int(body[1])
    let qos = (type >> 1) & 3
    let payloadStart = topicEnd + (qos == 1 ? 2 : 0)
    guard qos <= 1, body.count >= payloadStart else { return }
    let packet = Data(body[topicEnd..<payloadStart])
    let data = Data(body.dropFirst(payloadStart))
    if data.count < 4096 {
      if body.prefix(topicEnd) == field(inbox) {
        if ready {
          received(data)
        } else if qos == 1 {
          backlog.append((data, packet))
          return
        }
      } else if let address = pairTopic, pairSubscription == nil,
        body.prefix(topicEnd) == field(address)
      {
        pairingReceived(data)
      }
    }
    if qos == 1 { send(0x40, packet) }
  }
  deinit { stop() }
}
