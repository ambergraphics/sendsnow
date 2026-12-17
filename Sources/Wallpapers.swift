import Cocoa

final class WinterWallpapers: NSObject {
  private let titles = ["Rose Peaks", "Twilight Forest", "Northern Lights"]
  private let workspace = NSWorkspace.shared
  private let defaults = UserDefaults.standard

  func menu() -> NSMenu {
    let menu = NSMenu()
    for (index, title) in titles.enumerated() {
      let item = menu.addItem(withTitle: title, action: #selector(apply(_:)), keyEquivalent: "")
      item.target = self
      item.tag = index
    }
    menu.addItem(.separator())
    let restore = menu.addItem(
      withTitle: "Restore Previous Wallpaper", action: #selector(apply(_:)), keyEquivalent: "")
    restore.target = self
    restore.tag = -1
    return menu
  }

  private func dialog(_ title: String, _ message: String) {
    let a = NSAlert()
    a.messageText = title
    a.informativeText = message
    a.runModal()
  }

  @objc private func apply(_ sender: NSMenuItem) { applyTheme(sender.tag) }

  func applyTheme(_ index: Int) {
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? NSScreen.main,
      let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?
        .uint32Value,
      let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue()
    else { return }
    let key = "SendSnow.wallpaper." + (CFUUIDCreateString(nil, uuid) as String)
    do {
      guard let previous = workspace.desktopImageURL(for: screen) else {
        dialog("Couldn’t read your current wallpaper", "Your wallpaper hasn’t changed.")
        return
      }
      let folder = try FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
      ).appendingPathComponent("SendSnow/Wallpapers", isDirectory: true)
      let ours =
        previous.deletingLastPathComponent().standardizedFileURL.path
        == folder.standardizedFileURL.path
      if index == -1 {
        guard ours, let url = defaults.url(forKey: key) else {
          dialog(
            "No previous wallpaper",
            "This display no longer uses a SendSnow wallpaper.")
          return
        }
        try workspace.setDesktopImageURL(url, for: screen, options: [:])
        defaults.removeObject(forKey: key)
        return
      }
      let aspect = screen.frame.width / screen.frame.height
      let width = Int(min(3840, 3840 * aspect))
      let height = Int(CGFloat(width) / aspect)
      let target = folder.appendingPathComponent("winter-\(index)-\(width)x\(height).png")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      if !FileManager.default.fileExists(atPath: target.path) {
        guard let data = render(index, width: width, height: height) else {
          throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: target, options: .atomic)
      }
      try workspace.setDesktopImageURL(target, for: screen, options: [:])
      if !ours { defaults.set(previous, forKey: key) }
    } catch { dialog("Couldn’t change your wallpaper", error.localizedDescription) }
  }

  // Pixel buffer at a fixed maximum resolution, independent of display scale.
  func render(_ theme: Int, width: Int, height: Int) -> Data? {
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0),
      let ctx = NSGraphicsContext(bitmapImageRep: bitmap)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = ctx
    let scale = CGFloat(height) / 1000
    ctx.cgContext.scaleBy(x: scale, y: scale)
    let w = CGFloat(width) / scale
    func c(_ n: Int, _ alpha: CGFloat = 1) -> NSColor {
      NSColor(
        srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
        blue: CGFloat(n & 255) / 255, alpha: alpha)
    }
    func gradient(_ path: NSBezierPath, _ colors: [Int]) {
      NSGradient(colors: colors.map { c($0) })!.draw(in: path, angle: 90)
    }
    var state: UInt64 = 317 + UInt64(theme)
    func random() -> CGFloat {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return CGFloat(state >> 40) / 16_777_216
    }
    func disk(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: NSColor) {
      color.setFill()
      NSBezierPath(
        ovalIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
      ).fill()
    }
    let sky = [
      [0xF9B8B8, 0xFFCAB6, 0xAE9BCF, 0x494B8C], [0xBAE6F3, 0x7D9FCD, 0x353775, 0x151C43],
      [0x6BABC8, 0x367992, 0x132A51, 0x090E26],
    ][theme]
    gradient(NSBezierPath(rect: CGRect(x: 0, y: 0, width: w, height: 1000)), sky)
    if theme == 2 {
      for band in 0...1 {
        let color = band == 0 ? 0x75FFD7 : 0xA192FF
        for x in stride(from: CGFloat.zero, to: w, by: 1) {
          let y = 665 + 95 * sin(x / 340) + 49 * cos(x / 145) + CGFloat(band) * 67
          let h = 210 + 80 * cos(x / 205) + random() * 60
          let opacity = (0.25 + 0.12 * cos(x / 57)) * (0.75 + 0.25 * random())
          NSGradient(colors: [c(color, 0), c(color, opacity), c(color, opacity * 0.3), c(color, 0)]
          )!
          .draw(in: CGRect(x: x, y: y, width: 1.6, height: h), angle: 90)
        }
      }
    }
    for _ in 0..<420 {
      let x = random() * w
      let y = 480 + random() * 520
      disk(x, y, 0.2 + random(), c(0xFFFFFF, random() * (y - 480) / 520))
    }
    let mx = w * (theme == 1 ? 0.35 : 0.69)
    let my: CGFloat = theme == 0 ? 625 : 735
    NSGradient(colors: [
      c(0xFFE2C9, 0.4), c(0xFFE2C9, 0.16), c(0xFFE2C9, 0.015), c(0xFFE2C9, 0), c(0xFFE2C9, 0),
    ])!.draw(
      in: NSBezierPath(ovalIn: CGRect(x: mx - 235, y: my - 235, width: 470, height: 470)),
      relativeCenterPosition: .zero)
    disk(mx, my, theme == 0 ? 80 : 44, c(0xFFF7E4))
    let far = [
      [0xB482A9, 0x765F94, 0x554575], [0x5F7EAA, 0x435683, 0x323765],
      [0x436186, 0x254469, 0x1B3055],
    ][theme]
    for layer in 0..<3 {
      let path = NSBezierPath()
      path.move(to: .zero)
      var peaks = [CGPoint]()
      var x: CGFloat = -60
      while x < w + 260 {
        let y = CGFloat(455 - layer * 87) + random() * 95
        peaks.append(CGPoint(x: x, y: y))
        path.line(to: CGPoint(x: x, y: y))
        x += 35 + random() * 110
        peaks.append(CGPoint(x: x, y: y + random() * 100))
        path.line(to: peaks.last!)
        x += 26 + random() * 67
      }
      path.line(to: CGPoint(x: x, y: 0))
      path.close()
      c(far[layer]).setFill()
      path.fill()
      for i in 1..<(peaks.count - 1) {
        let a = peaks[i - 1]
        let p = peaks[i]
        let b = peaks[i + 1]
        let rise = min(p.y - a.y, p.y - b.y)
        if rise < 24 { continue }
        let snow = NSBezierPath()
        let left = (p.x - a.x) * rise / (p.y - a.y) * 0.45
        let right = (b.x - p.x) * rise / (p.y - b.y) * 0.45
        snow.move(to: p)
        snow.line(to: CGPoint(x: p.x + right, y: p.y - rise * 0.45))
        snow.line(to: CGPoint(x: p.x + right * 0.3, y: p.y - rise * 0.31))
        snow.line(to: CGPoint(x: p.x - left * 0.15, y: p.y - rise * 0.55))
        snow.line(to: CGPoint(x: p.x - left * 0.45, y: p.y - rise * 0.3))
        snow.line(to: CGPoint(x: p.x - left, y: p.y - rise * 0.45))
        snow.close()
        c(0xFFF9F2, theme == 0 ? 0.65 : 0.32).setFill()
        snow.fill()
      }
    }
    let forest = [
      [0x63517E, 0x3D3860, 0x21203D], [0x334972, 0x1D2950, 0x11142F],
      [0x162E4B, 0x10243B, 0x071325],
    ][theme]
    for layer in 0..<3 {
      let path = NSBezierPath()
      path.move(to: .zero)
      func land(_ x: CGFloat) -> CGFloat {
        CGFloat(280 - 105 * layer) + 42 * sin(x / 212 + CGFloat(layer) * 2.1) + 16 * cos(x / 124)
      }
      for x in stride(from: CGFloat.zero, through: w + 8, by: 8) {
        path.line(to: CGPoint(x: x, y: land(x)))
      }
      path.line(to: CGPoint(x: w + 8, y: 0))
      path.close()
      c(forest[layer]).setFill()
      path.fill()
      var x: CGFloat = -10
      while x < w + 25 {
        let prominence = abs(x / w - 0.5) * 2
        let h =
          (28 + random() * 100) * CGFloat(layer + 1) * (0.35 + prominence * prominence)
          * (theme == 1 ? 1.4 : 0.85)
        let y = land(x) - 5
        for part in 0...4 {
          let at = CGFloat(part) / 5
          let half = h * (0.15 - at * 0.12)
          let crown = NSBezierPath()
          crown.move(to: CGPoint(x: x - half, y: y + at * h * 0.83))
          crown.line(to: CGPoint(x: x, y: y + h * (0.35 + at * 0.83)))
          crown.line(to: CGPoint(x: x + half, y: y + at * h * 0.83))
          crown.close()
          crown.fill()
        }
        x += 5 + random() * CGFloat(10 + layer * 20)
      }
    }
    ctx.flushGraphics()
    return bitmap.representation(using: .png, properties: [:])
  }
}
