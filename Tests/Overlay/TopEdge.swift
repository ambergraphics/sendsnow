import AppKit

func checkSmoothCapEdges() {
  let scene = Snow(size: CGSize(width: 720, height: 480))
  scene.smoothWindowCaps = true
  let window = Surface(id: 161, frame: CGRect(x: 80, y: 180, width: 400, height: 140))
  scene.reconcile([window], at: 1)
  let bank = scene.banks.first { $0.id == window.id }!
  bank.heights = bank.heights.map { _ in 10 }
  bank.dirty = true
  bank.redraw()
  let path = bank.node.path!
  precondition(path.contains(CGPoint(x: bank.edge.midX - bank.edge.minX, y: 8)))
  precondition(!path.contains(CGPoint(x: 2, y: 2)))
  precondition(!path.contains(CGPoint(x: bank.edge.width - 2, y: 2)))
  scene.extras.step(90, in: scene)
  precondition(bank.node.children.count == 2, "A pointed frost sprite regrew beneath the cap")

  bank.continuesLeft = true
  bank.redraw()
  precondition(bank.node.path!.contains(CGPoint(x: 2, y: 8)))
  precondition(bank.heights.allSatisfy { $0 == 10 })
  print("PASS: window caps taper at real ends, stay continuous across a seam, and do not grow icicles")
}

func checkTopEdge() {
  let scene = Snow(size: CGSize(width: 720, height: 480))
  scene.smoothTopEdge = true
  let ceiling: CGFloat = 454
  let id: CGWindowID = 134
  let initialY: CGFloat = 434
  func placeRoof(at y: CGFloat, time: Double) {
    let frame = CGRect(x: 140, y: y - 150, width: 400, height: 150)
    scene.reconcile([Surface(id: id, frame: frame)], at: time, ceiling: ceiling)
  }
  placeRoof(at: initialY, time: 1)
  let bank = scene.banks.first { $0.id == id }!
  bank.heights = bank.heights.map { _ in 8 }
  bank.dirty = true
  bank.redraw()
  let profile = bank.heights
  let initialHeight = bank.node.path!.boundingBoxOfPath.height
  var previousHeight = initialHeight
  var previousAlpha = bank.node.alpha
  for (step, y) in [437.0, 440, 445, 448, 451, 452.5, 453.5, 454, 463, 472].enumerated() {
    placeRoof(at: y, time: Double(step + 3) * 0.5)
    precondition(scene.banks.contains { $0 === bank } && bank.node.position.y == y)
    precondition(bank.heights == profile && bank.node.alpha <= previousAlpha)
    let height = bank.node.path!.boundingBoxOfPath.height
    precondition(height <= previousHeight && height <= max(0, ceiling - y) + 0.001)
    if y <= 445 { precondition(height == initialHeight && bank.node.alpha == 1) }
    if y > 452 && y < 454 { precondition(height > 0 && bank.node.alpha > 0 && bank.node.alpha < 1) }
    if y >= ceiling { precondition(bank.node.alpha == 0) }
    previousAlpha = bank.node.alpha
    previousHeight = height
  }
  placeRoof(at: initialY, time: 6.5)
  precondition(scene.banks.contains { $0 === bank } && bank.heights == profile)
  precondition(bank.node.alpha == 1 && bank.node.path!.boundingBoxOfPath.height == initialHeight)
  precondition(scene.flakes.isEmpty)
  print("PASS: the cap stays on the same roof, clips under the menu bar and fades gradually at the boundary")
}
