import AppKit

func testNotch() {
  let gap = CGRect(x: 650, y: 920, width: 170, height: 36)
  let visible = CGRect(x: 0, y: 72, width: 1470, height: 848)
  let closed = NotchMotion.Pose(size: CGSize(width: gap.width, height: 1), opacity: 0)
  let compact = NotchMotion.Pose(size: SnowNotchView.size(expanded: false), opacity: 1)
  let full = NotchMotion.Pose(size: SnowNotchView.size(expanded: true), opacity: 1)
  let panel = full.frame(under: gap, in: visible)

  precondition(NotchMotion.pointer(CGPoint(x: gap.midX, y: gap.maxY), in: gap, panel: nil))
  precondition(NotchMotion.pointer(CGPoint(x: gap.midX, y: gap.minY), in: gap, panel: panel))
  precondition(!NotchMotion.pointer(CGPoint(x: gap.minX - 1, y: gap.midY), in: gap, panel: panel))
  precondition(!NotchMotion.pointer(CGPoint(x: panel.midX, y: panel.midY), in: gap, panel: nil))

  for (from, to) in [(closed, full), (full, closed), (compact, full), (full, compact)] {
    let motion = NotchMotion(from: from, to: to, start: 5, reduced: false)
    precondition(motion.sample(5) == from && motion.sample(5 + motion.duration) == to)
    precondition(NotchMotion(from: from, to: to, start: 5, reduced: true).sample(5) == to)
    var last = from
    for i in 1...120 {
      let now = 5 + motion.duration * Double(i) / 120
      let pose = motion.sample(now)
      let frame = pose.frame(under: gap, in: visible)
      precondition(visible.contains(frame) && frame.maxY == gap.minY)
      precondition(abs(frame.midX - gap.midX) <= 0.5)
      let forward = from.size.height < to.size.height
      let (a, b) = forward ? (last, pose) : (pose, last)
      precondition(a.size.width <= b.size.width && a.size.height <= b.size.height)
      precondition(a.opacity <= b.opacity && a.opacity >= 0 && b.opacity <= 1)
      let reverse = NotchMotion(from: pose, to: from, start: now, reduced: false)
      precondition(reverse.sample(now) == pose && reverse.sample(now + 1) == from)
      last = pose
    }
  }

  let secondary = CGRect(x: -1200, y: -640, width: 1200, height: 600)
  for x in [-1200, -690, -170] {
    let sensor = CGRect(x: x, y: -36, width: 170, height: 36)
    let frame = full.frame(under: sensor, in: secondary)
    precondition(secondary.contains(frame) && frame.maxY == secondary.maxY)
  }
  print(
    "PASS: notch top edge, hit area, display bounds, opening, closing, reversal and reduced motion")
}
