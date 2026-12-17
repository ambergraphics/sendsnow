import AppKit
import SpriteKit

func testMaple() {
  let cat = MapleLayer()
  precondition(cat.sublayers?.count == MaplePart.allCases.count)
  precondition(cat.sublayers!.allSatisfy { $0.animationKeys() == nil })
  cat.setReduced(false)
  cat.setActive(true)
  cat.stroke()
  precondition(
    cat.sublayers!.filter { $0.animation(forKey: "pose") != nil }.count
      == MapleMotion.pet.tracks.count)
  cat.feed()
  cat.stroke()
  precondition(
    cat.sublayers!.filter { $0.animation(forKey: "pose") != nil }.count
      == MapleMotion.meal.tracks.count)
  cat.celebrate()
  precondition(
    cat.sublayers!.filter { $0.animation(forKey: "pose") != nil }.count
      == MapleMotion.play.tracks.count)
  cat.setReduced(true)
  cat.feed()
  precondition(cat.sublayers!.filter { $0.animation(forKey: "pose") != nil }.count == 1)
  cat.setActive(false)
  precondition(cat.sublayers!.allSatisfy { $0.animationKeys() == nil })

  let desktop = MapleLayer()
  desktop.setReduced(false)
  desktop.setActive(true)
  _ = desktop.pickUp()
  desktop.carry(to: CGPoint(x: 180, y: 140))
  precondition(desktop.position == CGPoint(x: 180, y: 140))
  desktop.putDown()
  precondition(desktop.position == CGPoint(x: 180, y: -1.5))
  precondition(desktop.animation(forKey: "landing") != nil)
  desktop.setReduced(true)
  _ = desktop.pickUp()
  desktop.carry(to: CGPoint(x: 210, y: 90))
  desktop.putDown()
  precondition(desktop.position == CGPoint(x: 210, y: -1.5))
  precondition(desktop.animation(forKey: "landing") == nil)
  print("PASS: compositor preserves the dragged x position and respects Reduce Motion on landing")

  var hover = MapleHover()
  precondition(!hover.entered(CGPoint(x: -50, y: 68)))
  precondition(hover.entered(CGPoint(x: 20, y: 57)))
  precondition(!hover.entered(CGPoint(x: 2, y: 30)))
  precondition(!hover.entered(CGPoint(x: 36, y: 30)))
  precondition(!hover.entered(CGPoint(x: 2, y: 30)))
  precondition(!hover.entered(CGPoint(x: -80, y: 30)))
  precondition(hover.entered(CGPoint(x: 2, y: 30)))
  let sk = PetSprite(name: "companion")
  sk.trackPointer(CGPoint(x: 8, y: 48))
  precondition(sk.children.contains { $0.action(forKey: "pose") != nil })
  sk.feed()
  sk.celebrate()
  let visitor = PetSprite(name: "Maple")
  visitor.celebrate()
  precondition(visitor.children.count == 3)
  let portrait = MapleView.Portrait(play: 0, meal: 0)
  portrait.setFrameSize(CGSize(width: 314, height: 300))
  portrait.layout()
  precondition(portrait.cat.affineTransform().a > 2.8)
  let area = portrait.trackingAreas.first { $0.options.contains(.mouseEnteredAndExited) }!
  precondition(area.rect.contains(CGPoint(x: 157, y: 145)))
  precondition(!area.rect.contains(CGPoint(x: 3, y: 3)))
  portrait.cat.setReduced(false)
  portrait.cat.setActive(true)
  let enter = NSEvent.enterExitEvent(
    with: .mouseEntered, location: CGPoint(x: 157, y: 145),
    modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
    eventNumber: 1, trackingNumber: 1, userData: nil)!
  portrait.mouseEntered(with: enter)
  precondition(
    portrait.cat.sublayers!.filter { $0.animation(forKey: "pose") != nil }.count
      == MapleMotion.pet.tracks.count)
  portrait.cat.setActive(false)
  print("PASS: Maple portrait tracking area and AppKit mouse entry")
  for m: MapleMotion in [.still, .play, .meal, .greeting, .pet] {
    for (_, track) in m.tracks {
      precondition(track.last!.time <= m.duration)
      for (a, b) in zip(track, track.dropFirst()) { precondition(a.time < b.time) }
    }
  }

  let suite = UUID().uuidString
  let prefs = UserDefaults(suiteName: suite)!
  defer { prefs.removePersistentDomain(forName: suite) }
  prefs.set("Legacy", forKey: "pet")
  let home = SnowHome(prefs)
  precondition(home.pet == "Maple")
  home.pet = ""
  let next = SnowHome(prefs)
  precondition(next.pet.isEmpty)
  next.play()
  next.feed()
  next.feed()
  precondition(next.playCount == 1 && next.mealCount == 1 && next.fedAt != nil)
  precondition(next.pet.isEmpty && !next.sharingMaple)
  print("PASS: Maple animation tracks, idle, Reduce Motion, opt-out and local meals")
}
