import AppKit

struct SnowSendTarget {
  static let size = CGSize(width: 174, height: 44)

  static func frame(near source: CGPoint, inside area: CGRect) -> CGRect {
    let fit = area.insetBy(dx: 14, dy: 14)
    guard fit.width >= size.width, fit.height >= size.height else { return .zero }
    let right = source.x + 82
    let x = right + size.width <= fit.maxX ? right : source.x - 82 - size.width
    let above = source.y + 82
    let y = above + size.height <= fit.maxY ? above : source.y - 82 - size.height
    return CGRect(x: min(max(x, fit.minX), fit.maxX - size.width),
                  y: min(max(y, fit.minY), fit.maxY - size.height),
                  width: size.width, height: size.height).integral
  }

  static func caught(_ point: CGPoint, velocity: CGVector, by target: CGRect) -> Bool {
    guard !target.isEmpty else { return false }
    if target.contains(point) { return true }
    guard hypot(velocity.dx, velocity.dy) >= 300 else { return false }
    // A flick can enter the highlighted target just after the mouse is released.
    // Keep the reach short so ordinary throws elsewhere remain local.
    for i in 1...12 {
      let dt = Double(i) * 0.015
      let p = CGPoint(x: point.x + dt * velocity.dx, y: point.y + dt * velocity.dy)
      if target.contains(p) { return true }
    }
    return false
  }
}
