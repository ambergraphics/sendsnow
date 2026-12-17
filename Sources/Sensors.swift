import Foundation
import IOKit.hid

/// Own on the main thread. Both devices deliver on the same main run loop as AppKit.
/// SPU HID reports are undocumented and can be unavailable on another Mac or OS.
final class MotionSensors {
  private var channels = [Channel]()
  private var gravityX = 0.0
  private var previous: SIMD3<Double>?
  private var lastImpulse = -Double.infinity
  private var lastSample = -Double.infinity
  private var lidDegrees: Double?
  private(set) var bumpSerial = 0

  var hasAccel: Bool { ProcessInfo.processInfo.systemUptime - lastSample < 0.5 }
  var rollDegrees: Double { asin(min(1, max(-1, gravityX))) * 180 / .pi }
  var angle: Double? { lidDegrees }
  var tilt: Double {
    guard hasAccel else { return 0 }
    return Self.normalizedTilt(gravityX)
  }
  static func normalizedTilt(_ gravityX: Double) -> Double {
    // Reject desk vibration before mapping a deliberate 5–18 degree roll.
    let magnitude = min(1, max(0, abs(gravityX) - 0.06) / 0.25)
    return gravityX < 0 ? -magnitude : magnitude
  }

  func start() {
    precondition(Thread.isMainThread)
    guard channels.isEmpty else { return }
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault,
        IOServiceMatching("AppleSPUHIDDevice"), &iterator) == KERN_SUCCESS
    else { return }
    defer { IOObjectRelease(iterator) }
    while true {
      let service = IOIteratorNext(iterator)
      guard service != 0 else { break }
      defer { IOObjectRelease(service) }
      let page = Self.number(service, "PrimaryUsagePage")
      let usage = Self.number(service, "PrimaryUsage")
      switch (page, usage) {
      case (0xFF00, 3):
        if let channel = Channel(
          service, interval: 12_500,
          receive: { [weak self] data in
            self?.acceleration(data)
          })
        {
          channels.append(channel)
        }
      case (0x20, 138):
        if let channel = Channel(
          service, interval: 50_000,
          receive: { [weak self] data in
            guard data.count >= 3, data[0] == 1 else { return }
            let degrees = Int(data[1]) | (Int(data[2] & 1) << 8)
            if degrees <= 180 { self?.lidDegrees = Double(degrees) }
          })
        {
          channels.append(channel)
        }
      default: break
      }
    }
  }

  func stop() {
    precondition(Thread.isMainThread)
    channels.removeAll()
    previous = nil
    lastSample = -.infinity
    lidDegrees = nil
    gravityX = 0
  }

  private func acceleration(_ bytes: UnsafeRawBufferPointer) {
    guard bytes.count == 22 else { return }
    func g(_ offset: Int) -> Double {
      Double(Int32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: Int32.self)))
        / 65536
    }
    let sample = SIMD3(g(6), g(10), g(14))
    let now = ProcessInfo.processInfo.systemUptime
    let dt = now - lastSample
    if let previous, dt < 0.5 {
      let delta = sample - previous
      if (delta * delta).sum() > 0.20 * 0.20 && now - lastImpulse > 2.0 {
        lastImpulse = now
        bumpSerial &+= 1
      }
      gravityX += (sample.x - gravityX) * (1 - exp(-dt / 0.085))
    } else {
      gravityX = sample.x
    }
    previous = sample
    lastSample = now
  }

  private static func number(_ entry: io_registry_entry_t, _ key: String) -> Int? {
    (IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
      .takeRetainedValue() as? NSNumber)?.intValue
  }

  private final class Channel {
    let device: IOHIDDevice
    let receive: (UnsafeRawBufferPointer) -> Void
    let buffer: UnsafeMutablePointer<UInt8>
    private var driver: io_service_t = 0

    init?(
      _ service: io_service_t, interval: Int, receive: @escaping (UnsafeRawBufferPointer) -> Void
    ) {
      guard let hid = IOHIDDeviceCreate(kCFAllocatorDefault, service),
        IOHIDDeviceOpen(hid, 0) == kIOReturnSuccess
      else { return nil }
      self.device = hid
      self.receive = receive
      self.buffer = .allocate(capacity: 64)
      IOHIDDeviceRegisterInputReportCallback(
        hid, buffer, 64,
        { context, status, _, _, _, packet, length in
          guard let context, status == kIOReturnSuccess, length > 0, length <= 64 else { return }
          let channel = Unmanaged<Channel>.fromOpaque(context).takeUnretainedValue()
          channel.receive(UnsafeRawBufferPointer(start: packet, count: length))
        }, Unmanaged.passUnretained(self).toOpaque())
      IOHIDDeviceScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)

      // Touch only this device's idle driver. Leave active drivers and other
      // sensors alone, including the gyro and ambient light sensor.
      var interface: io_service_t = 0
      guard IORegistryEntryGetChildEntry(service, kIOServicePlane, &interface) == KERN_SUCCESS
      else { return }
      defer { IOObjectRelease(interface) }
      var child: io_service_t = 0
      guard IORegistryEntryGetChildEntry(interface, kIOServicePlane, &child) == KERN_SUCCESS else {
        return
      }
      guard IOObjectConformsTo(child, "AppleSPUHIDDriver") != 0,
        MotionSensors.number(child, "ReportInterval") == 0,
        IORegistryEntrySetCFProperty(child, "ReportInterval" as CFString, interval as NSNumber)
          == KERN_SUCCESS
      else {
        IOObjectRelease(child)
        return
      }
      driver = child
    }

    deinit {
      IOHIDDeviceUnscheduleFromRunLoop(
        device, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      if driver != 0 {
        IORegistryEntrySetCFProperty(driver, "ReportInterval" as CFString, 0 as NSNumber)
        IOObjectRelease(driver)
      }
      IOHIDDeviceClose(device, 0)
      buffer.deallocate()
    }
  }
}
