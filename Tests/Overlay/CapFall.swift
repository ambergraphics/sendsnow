import AppKit

func checkCapFall() {
  for lid in [98.0, 82.0] {
    let scene = Snow(size: CGSize(width: 1080, height: 600))
    scene.lightOverlay = true
    scene.gravity.experimentalCapFall = true
    scene.intensityPercent = 0
    scene.nextPowerCheck = .infinity
    let floor = Bank(CGRect(x: 0, y: 0, width: 1080, height: 1))
    let roofs = [
      Bank(CGRect(x: 100, y: 290, width: 432, height: 1), id: 64),
      Bank(CGRect(x: 605, y: 240, width: 270, height: 1), id: 65),
    ]
    for roof in roofs { roof.heights = roof.heights.indices.map { $0.isMultiple(of: 3) ? 13 : 10 } }
    scene.banks = [floor] + roofs
    func area(_ bank: Bank) -> CGFloat { bank.heights.reduce(0, +) * bank.step }
    let before = roofs.map(area)
    let floorBefore = area(floor)
    scene.gravity.angle = 90
    let dt = 1.0 / 30
    for (i, jitter) in [91.0, 93, 88, 85].enumerated() {
      scene.gravity.tick(scene: scene, dt: dt, time: 1 + Double(i) * dt,
                         lean: i.isMultiple(of: 2) ? -0.09 : 0.09, lid: jitter, bumps: 0)
    }
    precondition(scene.flakes.isEmpty && roofs.map(area) == before)

    scene.gravity.tick(scene: scene, dt: dt, time: 1.24, lean: 0, lid: lid, bumps: 0)
    let first = scene.flakes
    precondition(!first.isEmpty && first.count <= 12)
    precondition(first.allSatisfy { $0.grainArea > 20 && $0.size.width > 6 && $0.vy < 0 })
    precondition(first.contains { $0.size.width > 15 })
    let released = first.reduce(0) { $0 + $1.grainArea }
    precondition(abs(before.reduce(0, +) - roofs.map(area).reduce(0, +) - released) < 0.001)
    precondition(area(floor) == floorBefore)

    // Let the same queued fall finish after the motion has stopped.
    for i in 1...75 {
      scene.update(1.34 + Double(i) * dt)
      precondition(scene.flakes.filter { $0.grainArea > 0 }.count <= 48)
    }
    for (initial, roof) in zip(before, roofs) {
      precondition(area(roof) < initial * 0.18)
      precondition(roof.heights.allSatisfy { (0.58...1.04).contains($0) },
                   "lid \(lid), roof \(roof.id), layer \(roof.heights.min()!)…\(roof.heights.max()!)")
    }
  }
  print("PASS: lid opening and closing still shed the loose layer in clumps")

  for lean in [-0.39, 0.39] {
    let scene = Snow(size: CGSize(width: 720, height: 600))
    scene.lightOverlay = true
    scene.gravity.experimentalCapFall = true
    scene.intensityPercent = 0
    scene.nextPowerCheck = .infinity
    let roof = Bank(CGRect(x: 120, y: 380, width: 420, height: 1), id: 64)
    roof.heights = roof.heights.indices.map { $0.isMultiple(of: 4) ? 13 : 10 }
    scene.banks = [roof]
    let initial = roof.heights
    let total = initial.reduce(0, +)
    func centerOfMass() -> CGFloat {
      roof.heights.enumerated().reduce(0) { $0 + CGFloat($1.offset) * $1.element }
        / roof.heights.reduce(0, +)
    }
    let startCenter = centerOfMass()
    let dt = 1.0 / 30
    for i in 1...3 {
      scene.gravity.tick(scene: scene, dt: dt, time: Double(i) * dt, lean: lean * 0.7, lid: 90, bumps: 0)
    }
    precondition(roof.heights == initial && scene.flakes.isEmpty)
    for i in 1...5 where roof.heights == initial {
      scene.gravity.tick(scene: scene, dt: dt, time: 1 + Double(i) * dt, lean: lean, lid: 90, bumps: 0)
    }
    precondition((centerOfMass() - startCenter) * lean > 0 && scene.flakes.isEmpty)
    precondition(abs(roof.heights.reduce(0, +) - total) < 0.001)
    let beforeSlip = centerOfMass()
    for _ in 1...17 {
      _ = roof.rollCap(drive: lean, dt: dt, releaseLimit: 0, in: scene)
    }
    let slipDistance = abs(centerOfMass() - beforeSlip) * roof.step
    precondition(slipDistance > 2 && slipDistance < 62,
                 "Cap traveled \(slipDistance) pt in 567 ms with no fall")
    let lip = lean < 0 ? roof.edge.minX : roof.edge.maxX
    var heavyClumps = 0
    var smallest = CGFloat.infinity
    var largest: CGFloat = 0
    var lastBreak = -100
    var loose = roof.visibleLooseSnow()
    for i in 1...450 {
      scene.update(2 + Double(i) * dt)
      let before = roof.heights.reduce(0, +)
      let count = scene.flakes.count
      if loose >= Bank.minimumCapClump {
        loose -= roof.rollCap(drive: lean, dt: dt, releaseLimit: loose, in: scene).released
      }
      let emitted = scene.flakes.dropFirst(count)
      precondition(emitted.allSatisfy { $0.position.x == lip && $0.vx * lean > 0 && $0.vy < 0 })
      precondition(emitted.allSatisfy { $0.spin * lean < 0 }, "A rolling clump spun against its travel")
      if !emitted.isEmpty {
        precondition(i - lastBreak >= 5, "Snow left the lip as an uninterrupted stream")
        lastBreak = i
      }
      precondition(abs((before - roof.heights.reduce(0, +)) * roof.step
        - emitted.reduce(0) { $0 + $1.grainArea }) < 0.001)
      heavyClumps += emitted.filter { $0.size.width > 8 }.count
      for clump in emitted {
        smallest = min(smallest, clump.grainArea)
        largest = max(largest, clump.grainArea)
      }
      precondition(scene.flakes.filter { $0.grainArea > 0 }.count <= 48)
    }
    precondition(heavyClumps >= 8 && roof.heights.reduce(0, +) < total * 0.18)
    precondition(largest >= 105 && largest > smallest * 2)
    precondition(roof.heights.filter { $0 <= 1.15 }.count >= roof.heights.count - 5
                 && roof.heights.allSatisfy { $0 >= 0.58 },
                 "lean \(lean), layer \(roof.heights.min()!)…\(roof.heights.max()!)")
  }
  print("PASS: at tilt, roof snow moves in slow patches and coarse clumps leave the lip with pauses")

  for lean in [-0.39, 0.39] {
    let scene = Snow(size: CGSize(width: 720, height: 600))
    var profiles = [[CGFloat]]()
    for hz in [15, 30, 60] {
      let roof = Bank(CGRect(x: 120, y: 380, width: 420, height: 1), id: 64)
      roof.heights = roof.heights.indices.map { i in
        let distance = (CGFloat(i) - CGFloat(roof.heights.count / 2)) / 4
        return roof.thinCap(at: i) + 10 * exp(-distance * distance / 2)
      }
      let initialArea = roof.looseSnowArea()
      let start = roof.heights.count / 2
      for _ in 0..<(hz * 2 / 3) {
        _ = roof.rollCap(drive: lean, dt: 1 / Double(hz), releaseLimit: 0, in: scene)
      }
      let loose = roof.heights.indices.map { max(0, roof.heights[$0] - roof.thinCap(at: $0)) }
      let center = loose.enumerated().reduce(CGFloat.zero) { $0 + CGFloat($1.offset) * $1.element }
        / loose.reduce(0, +)
      precondition((center - CGFloat(start)) * roof.step * (lean > 0 ? 1 : -1) > 15)
      precondition(loose.max()! >= 6 && abs(roof.looseSnowArea() - initialArea) < 0.001)
      profiles.append(loose)
    }
    precondition(profiles.dropFirst().allSatisfy { profile in
      zip(profile, profiles[0]).allSatisfy { abs($0 - $1) < 0.001 }
    })
  }
  print("PASS: a coherent mound travels downhill and keeps its mass and profile at 15, 30 and 60 Hz")

  for lean in [-0.5, 0.5] {
    let scene = Snow(size: CGSize(width: 720, height: 600))
    scene.lightOverlay = true
    scene.intensityPercent = 0
    scene.nextPowerCheck = .infinity
    scene.gravity.nextGust = .infinity
    let inputGravity = Gravity()
    inputGravity.experimentalCapFall = true
    inputGravity.nextGust = .infinity
    let roof = Bank(CGRect(x: 120, y: 380, width: 120, height: 1), id: 64)
    scene.banks = [roof]
    let dt = 1.0 / 30
    var time = 1.0
    func tick(lid: Double = 90) -> [Flake] {
      time += dt
      scene.update(time)
      let existing = scene.flakes.count
      inputGravity.tick(scene: scene, dt: dt, time: time, lean: lean, lid: lid, bumps: 0)
      precondition(scene.flakes.count <= 48)
      return Array(scene.flakes.dropFirst(existing))
    }

    for frame in 1...600 {
      // Replenishing a small amount while held must not sustain an edge stream.
      roof.heights = roof.heights.indices.map { frame < 10 ? 0 : roof.thinCap(at: $0) + 0.9 }
      precondition(tick(lid: frame.isMultiple(of: 30) ? 104 : 90).isEmpty)
    }
    precondition(tick().isEmpty)

    for _ in 1...3 {
      let lip = lean < 0 ? roof.edge.minX : roof.edge.maxX
      roof.heights = roof.heights.map { _ in 9 }
      var released: CGFloat = 0
      var largest: CGFloat = 0
      for _ in 1...180 {
        let clumps = tick()
        precondition(clumps.allSatisfy { $0.position.x == lip && $0.vx * lean > 0 })
        released += clumps.reduce(0) { $0 + $1.grainArea }
        largest = max(largest, clumps.map(\.size.width).max() ?? 0)
      }
      precondition(released > 600 && largest > 12 && scene.flakes.isEmpty)
      // Do not change the angle to rearm the next burst.
      for i in 1...90 {
        roof.heights = roof.heights.indices.map { roof.thinCap(at: $0) + CGFloat(i) / 105 }
        precondition(tick().isEmpty)
      }
    }
  }
  print("PASS: a held tilt stays quiet through thin snowfall and releases three rebuilt caps without an angle change")
}
