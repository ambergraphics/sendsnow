import AppKit

/// Coordinates are in points above the centre of Maple's footprint, in both renderers.
enum MaplePart: String, CaseIterable {
  // The face and paws must pass in front of the dish at mealtimes.
  case shadow = "Shadow"
  case bowl = "Bowl"
  case scoop = "Scoop"
  case left, middle, right
  case sit = ""
  case crouch = "Crouch"
  case bat = "Bat"
  case leap = "Leap"
  case sleep = "Sleep"
  case yarn = "Yarn"
  case heart = "Heart"

  var image: CGImage? {
    let name = [.left, .middle, .right].contains(self) ? "Kibble" : rawValue
    return NSImage(named: "Maple" + name)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
  }

  private var width: CGFloat {
    switch self {
    case .sit: return 76
    case .crouch: return 85
    case .bat: return 94
    case .leap: return 103
    case .sleep: return 89
    case .shadow: return 82
    case .yarn: return 25
    case .heart: return 16
    case .bowl: return 50
    case .scoop: return 48
    case .left, .middle, .right: return 11
    }
  }

  func size(for image: CGImage) -> CGSize {
    CGSize(width: width, height: width * CGFloat(image.height) / CGFloat(image.width))
  }

  var anchor: CGPoint {
    switch self {
    case .shadow, .yarn, .scoop, .left, .middle, .right, .heart:
      return CGPoint(x: 0.5, y: 0.5)
    default: return CGPoint(x: 0.5, y: 0)
    }
  }

  var restingOpacity: CGFloat { self == .shadow || self == .sit ? 1 : 0 }
}

struct MapleKey {
  let time: Double
  let point: CGPoint
  let angle: CGFloat
  let opacity: CGFloat

  init(_ time: Double, _ x: CGFloat, _ y: CGFloat = 0, tilt: CGFloat = 0, alpha: CGFloat = 1) {
    self.time = time
    point = CGPoint(x: x, y: y)
    angle = tilt
    opacity = alpha
  }
}

/// One set of poses and timings for the desktop, the receipt and the studio.
enum MapleMotion {
  typealias Key = MapleKey
  typealias Track = [Key]
  case play, meal, greeting, pet, still

  var duration: Double {
    switch self {
    case .play: return 2.8
    case .meal: return 5.3
    case .greeting, .pet: return 1
    case .still: return 1.2
    }
  }

  var tracks: [MaplePart: Track] {
    switch self {
    case .still:
      return [.heart: [Key(0, 25, 72), Key(0.94, 25, 72), Key(1.2, 25, 72, alpha: 0)]]
    case .pet:
      // Lean into a stroke. Keep the feet planted even on a narrow snowbank.
      return [
        .sit: [
          Key(0, 0), Key(0.13, 0, -1.2, tilt: -0.024),
          Key(0.32, 0, 0, tilt: 0.063), Key(0.55, 0, 0, tilt: 0.05),
          Key(0.82, 0, 0, tilt: -0.014), Key(0.99, 0),
        ],
        .heart: heart(start: 0.07, x: 25),
      ]
    case .greeting:
      return [
        .sit: [
          Key(0, 0), Key(0.09, 0, -2, tilt: 0.03), Key(0.2, 0, 8),
          Key(0.3, 0, 11, tilt: -0.07), Key(0.4, 0, 8), Key(0.52, 0),
          Key(0.62, 0, 2, tilt: 0.02), Key(0.75, 0),
        ],
        .heart: heart(start: 0.08, x: 25),
      ]
    case .play:
      return [
        .sit: [
          Key(0, 0), Key(0.28, -2, tilt: -0.025), Key(0.37, -5, -2),
          Key(0.39, -5, -2, alpha: 0), Key(1.93, 2, -2, alpha: 0),
          Key(1.96, 2, -2), Key(2.07, 0, 2, tilt: 0.03), Key(2.23, 0),
        ],
        .shadow: [
          Key(0, 0), Key(0.52, -12), Key(0.8, -9), Key(1.16, -16),
          Key(1.46, 8, alpha: 0.45), Key(1.68, 23), Key(1.95, 4), Key(2.2, 0),
        ],
        .crouch: [
          Key(0.37, -6, alpha: 0), Key(0.39, -6), Key(0.5, -11), Key(0.63, -13),
          Key(0.66, -13, alpha: 0), Key(0.93, -10, alpha: 0), Key(0.95, -10),
          Key(1.09, -16), Key(1.18, -16, -2), Key(1.21, -16, alpha: 0),
          Key(1.65, 20, alpha: 0), Key(1.68, 21), Key(1.74, 23, -2), Key(1.85, 15),
          Key(1.93, 5), Key(1.96, 4, alpha: 0),
        ],
        .bat: [
          Key(0.63, -14, alpha: 0), Key(0.66, -14), Key(0.76, -6, tilt: 0.06),
          Key(0.87, -7, tilt: 0.03), Key(0.93, -9), Key(0.95, -9, alpha: 0),
        ],
        .leap: [
          Key(1.18, -16, alpha: 0), Key(1.21, -13, 1, tilt: 0.02),
          Key(1.31, -6, 8), Key(1.43, 3, 11, tilt: -0.045),
          Key(1.55, 13, 8, tilt: -0.09), Key(1.65, 21, 2, tilt: -0.11),
          Key(1.68, 22, 0, alpha: 0),
        ],
        .yarn: [
          Key(0.18, 70, 13, alpha: 0), Key(0.31, 63, 12, tilt: 0.56),
          Key(0.52, 50, 12, tilt: 1.6), Key(0.74, 40, 14, tilt: 2.4),
          Key(0.84, 44, 35, tilt: 2), Key(0.94, 47, 48, tilt: 1.6),
          Key(1.04, 51, 52, tilt: 1.2), Key(1.14, 54, 48, tilt: 0.8),
          Key(1.24, 58, 34, tilt: 0.4), Key(1.34, 61, 12),
          Key(1.44, 65, 23, tilt: -0.3), Key(1.53, 68, 26, tilt: -0.58),
          Key(1.61, 71, 23, tilt: -0.8), Key(1.73, 76, 12, tilt: -1.25),
          Key(1.85, 77, 14, tilt: -1.38, alpha: 0),
        ],
        .heart: heart(start: 1.98, x: 30),
      ]
    case .meal:
      return [
        .sit: [
          Key(0, 0), Key(0.3, -9, tilt: 0.04), Key(1.05, -10),
          Key(1.2, -6, -2), Key(1.23, -6, -2, alpha: 0), Key(2.95, 7, alpha: 0),
          Key(2.98, 7), Key(3.12, 4, 2, tilt: 0.055), Key(3.32, 0),
          Key(3.61, 0, -2), Key(3.66, 0, alpha: 0), Key(5.03, 0, alpha: 0),
          Key(5.08, 0), Key(5.21, 0, 2), Key(5.3, 0),
        ],
        .shadow: [
          Key(0, 0), Key(0.3, -9), Key(1.05, -10), Key(1.57, 13),
          Key(2.8, 13), Key(3.32, 0),
        ],
        .bowl: [
          Key(0.16, 48, 3, alpha: 0), Key(0.34, 48, 0), Key(3.08, 48),
          Key(3.32, 48, alpha: 0),
        ],
        .scoop: [
          Key(0, 7, 76, tilt: 0.18, alpha: 0), Key(0.28, 17, 69, tilt: 0.1),
          Key(0.45, 28, 64), Key(0.6, 30, 65, tilt: -0.47),
          Key(0.8, 30, 65, tilt: -0.9), Key(0.95, 25, 73, tilt: -0.4),
          Key(1.14, 8, 78, tilt: 0.08, alpha: 0),
        ],
        .left: pour(0.55, to: 39, height: 18, bite: 1.79),
        .middle: pour(0.65, to: 47, height: 21, bite: 2.21),
        .right: pour(0.75, to: 56, height: 18, bite: 2.64),
        .crouch: [
          Key(1.2, -6, alpha: 0), Key(1.23, -6), Key(1.35, 1, 2), Key(1.45, 6),
          Key(1.56, 12, 1.5), Key(1.72, 12, tilt: -0.075), Key(1.81, 12, tilt: -0.085),
          Key(1.99, 10, 2, tilt: 0.055), Key(2.18, 14, tilt: -0.095),
          Key(2.26, 14, tilt: -0.085), Key(2.43, 12, 2, tilt: 0.04),
          Key(2.61, 16, tilt: -0.10), Key(2.71, 16, tilt: -0.08),
          Key(2.89, 11, 1.5), Key(2.95, 8), Key(2.98, 8, alpha: 0),
        ],
        .sleep: [
          Key(3.61, 0, alpha: 0), Key(3.66, 0), Key(4.4, 0, 1),
          Key(4.94, 0), Key(5.03, 0), Key(5.08, 0, alpha: 0),
        ],
        .heart: heart(start: 2.96, x: 34),
      ]
    }
  }

  private func heart(start: Double, x: CGFloat) -> Track {
    [
      Key(start, x, 57, alpha: 0), Key(start + 0.17, x + 3, 68, tilt: 0.1),
      Key(start + 0.46, x, 75, tilt: -0.045), Key(start + 0.81, x + 1, 81, alpha: 0),
    ]
  }

  private func pour(_ start: Double, to x: CGFloat, height: CGFloat, bite: Double) -> Track {
    // The loaded scoop rotates about its handle. Each portion leaves its lip in turn.
    let i = (start - 0.55) * 10
    let edge = 53 - CGFloat(i) * 2
    let drop = 59 - CGFloat(i) * 5
    return [
      Key(0, 26, 81, alpha: 0), Key(0.28, 33 - CGFloat(i) * 6, 74),
      Key(0.45, 44 - CGFloat(i) * 5, 68),
      Key(start, edge, drop, tilt: -0.5),
      Key(start + 0.14, (edge + x) * 0.5, drop - 8, tilt: -1.35),
      Key(start + 0.22, 0.2 * edge + 0.8 * x, height + 12, tilt: -2),
      Key(start + 0.28, x, height), Key(start + 0.33, x, height + 1),
      Key(start + 0.38, x, height), Key(bite - 0.08, x, height),
      Key(bite, x, height - 2, alpha: 0),
    ]
  }
}

/// Local coordinates relative to the centre of Maple's paws. A small margin on
/// exit keeps a moving snow surface from triggering repeated greetings.
struct MapleHover {
  private var inside = false

  mutating func entered(_ point: CGPoint) -> Bool {
    let wasInside = inside
    let margin: CGFloat = inside ? 5 : 0
    let body = CGRect(x: -37, y: 1, width: 70, height: 45).insetBy(dx: -margin, dy: -margin)
    let head = CGRect(x: -9, y: 36, width: 47, height: 37).insetBy(dx: -margin, dy: -margin)
    inside = body.contains(point) || head.contains(point)
    return inside && !wasInside
  }
}

/// Plans a short outing, then leaves Maple at her new favourite spot for a while.
struct MapleWander {
  private var next: TimeInterval?
  private var first = true

  mutating func deferWalk(at time: TimeInterval, for delay: TimeInterval = 10) {
    next = max(next ?? 0, time + delay)
  }

  mutating func plan(from x: CGFloat, within range: ClosedRange<CGFloat>,
    at time: TimeInterval
  ) -> MapleTrip? {
    guard range.upperBound - range.lowerBound >= 100 else { return nil }
    guard let deadline = next else {
      next = time + (first ? .random(in: 5...8) : .random(in: 16...30))
      first = false
      return nil
    }
    guard time >= deadline else { return nil }
    let brisk = Int.random(in: 0...2) == 0
    let stride: CGFloat = brisk ? .random(in: 218...365) : .random(in: 135...258)
    let left = x - range.lowerBound
    let right = range.upperBound - x
    let direction: CGFloat
    if left < stride * 0.75 { direction = 1 }
    else if right < stride * 0.75 { direction = -1 }
    else { direction = Bool.random() ? 1 : -1 }
    let target = min(range.upperBound, max(range.lowerBound, x + stride * direction))
    let trip = MapleTrip(from: x, to: target, brisk: brisk)
    next = time + trip.duration + .random(in: 16...30)
    return trip
  }
}

struct MapleTrip {
  let from: CGFloat
  let to: CGFloat
  let brisk: Bool
  var direction: CGFloat { to >= from ? 1 : -1 }
  var duration: Double { max(0.65, Double(abs(to - from)) / (brisk ? 169 : 83)) }

  // Reuse the matching side-on crouch and stretched pose. Keep each contact
  // on the ground, with a shorter and higher airborne phase on the run.
  var tracks: [MaplePart: MapleMotion.Track] {
    let count = max(1, Int((duration / (brisk ? 0.36 : 0.51)).rounded()))
    let cycle = duration / Double(count)
    let rise: CGFloat = brisk ? 9 : 3.5
    var gather = [MapleKey(0, 0, alpha: 0)]
    var reach = [MapleKey(0, 0, alpha: 0)]
    for i in 0..<count {
      let start = Double(i) * cycle
      let last = i == count - 1
      gather.append(contentsOf: [
        MapleKey(start + cycle * 0.10, 0, tilt: 0.02),
        MapleKey(start + cycle * 0.38, 1, tilt: 0.015),
        MapleKey(start + cycle * 0.41, 1, alpha: 0),
        MapleKey(start + cycle * 0.72, 0, alpha: 0),
        MapleKey(start + cycle * 0.76, 0, tilt: -0.035),
        MapleKey(start + cycle * 0.94, 0, tilt: -0.012, alpha: last ? 0 : 1),
      ])
      reach.append(contentsOf: [
        MapleKey(start + cycle * 0.38, -2, 1, tilt: 0.02, alpha: 0),
        MapleKey(start + cycle * 0.41, -1, 2, tilt: 0.015),
        MapleKey(start + cycle * 0.55, 1, rise),
        MapleKey(start + cycle * 0.72, 2, 1, tilt: -0.035),
        MapleKey(start + cycle * 0.76, 2, tilt: -0.035, alpha: 0),
      ])
    }
    gather.append(MapleKey(duration, 0, alpha: 0))
    reach.append(MapleKey(duration, 0, alpha: 0))
    return [
      .sit: [
        MapleKey(0, 0), MapleKey(cycle * 0.1, 0, alpha: 0),
        MapleKey(duration - cycle * 0.17, 0, alpha: 0), MapleKey(duration, 0),
      ],
      .crouch: gather, .leap: reach,
    ]
  }
}
