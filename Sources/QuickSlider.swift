import SwiftUI

/// Direct dragging never animates behind the pointer. Key and VoiceOver steps are 5%.
struct SnowSlider: View {
  @Binding var value: Int
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.isEnabled) private var enabled
  @FocusState private var focused: Bool
  @State private var dragging = false
  @State private var hovered = false

  init(value: Binding<Int>) { _value = value }

  private let inset: CGFloat = 14
  private let honey = Color(red: 1, green: 0.74, blue: 0.33)
  private let coral = Color(red: 1, green: 0.43, blue: 0.32)
  private let berry = Color(red: 0.86, green: 0.14, blue: 0.26)
  private let cream = Color(red: 1, green: 0.97, blue: 0.84)

  private func adjust(_ amount: Int) {
    guard enabled else { return }
    withAnimation(reduced ? nil : .easeOut(duration: 0.12)) {
      value = max(0, min(100, value + amount))
    }
  }

  private func track(fill: CGFloat) -> some View {
    ZStack(alignment: .leading) {
      Color(red: 0.19, green: 0.10, blue: 0.18).opacity(0.70)
      LinearGradient(colors: [honey, coral, berry], startPoint: .leading, endPoint: .trailing)
        .frame(width: fill)
        .overlay {
          LinearGradient(
            colors: [.white.opacity(0.34), .clear, .black.opacity(0.13)],
            startPoint: .top, endPoint: .bottom)
        }
    }
    .frame(height: 18)
    .clipShape(Capsule())
    .overlay { Capsule().strokeBorder(cream.opacity(0.23)) }
    .padding(.horizontal, 4)
  }

  private func star(at percentage: Int) -> some View {
    let lit = value >= percentage
    return Image(systemName: "sparkle")
      .font(.system(size: 9, weight: .bold))
      .foregroundStyle(cream.opacity(lit ? 1 : 0.45))
      .frame(width: 10, height: 10)
      .scaleEffect(lit || reduced ? 1 : 0.73)
      .animation(reduced ? nil : .easeOut(duration: 0.14), value: lit)
  }

  private var snowball: some View {
    let keyboard = focused && NSApp.isFullKeyboardAccessEnabled
    let lifted = keyboard || hovered || dragging
    return Circle()
      .fill(
        RadialGradient(
          colors: [.white, cream, Color(red: 0.92, green: 0.75, blue: 0.76)],
          center: UnitPoint(x: 0.38, y: 0.26), startRadius: 2, endRadius: 19)
      )
      .overlay { Circle().strokeBorder(.white.opacity(0.82)) }
      .overlay {
        Image(systemName: "heart.fill")
          .font(.system(size: 12, weight: .bold))
          .foregroundStyle(
            LinearGradient(
              colors: [coral, berry], startPoint: .top, endPoint: .bottom)
          )
          .rotationEffect(.degrees(dragging && !reduced ? -12 : 0))
      }
      .frame(width: 24, height: 24)
      .shadow(color: .black.opacity(0.34), radius: 2, y: 1)
      .shadow(color: honey.opacity(keyboard ? 0.8 : 0), radius: 4)
      .scaleEffect(reduced ? 1 : (dragging ? 1.12 : (lifted ? 1.06 : 1)))
      .animation(reduced ? nil : .easeOut(duration: 0.13), value: lifted)
      .animation(reduced ? nil : .spring(response: 0.23, dampingFraction: 0.74), value: dragging)
  }

  var body: some View {
    GeometryReader { proxy in
      let length = max(1, proxy.size.width - inset * 2)
      let x = inset + length * CGFloat(max(0, min(value, 100))) / 100
      ZStack(alignment: .leading) {
        track(fill: value == 0 ? 0 : x - 4)
        ForEach(1...3, id: \.self) { i in
          star(at: i * 25)
            .offset(x: inset + length * CGFloat(i) / 4 - 5)
        }
        snowball.offset(x: x - 12)
      }
      .frame(width: proxy.size.width, height: 28)
      .contentShape(Rectangle())
      .overlay {
        SnowTrack { location, down in
          guard enabled else { return }
          if down && !dragging { focused = true }
          if dragging != down { dragging = down }
          let progress = (location - inset) / length
          let next = Int((100 * max(0, min(1, progress))).rounded())
          if next != value { value = next }
        }
        .accessibilityHidden(true)
      }
      .onHover { hovered = $0 }
    }
    .frame(height: 28)
    .opacity(enabled ? 1 : 0.5)
    .contentShape(.focusEffect, Path())
    .focusable(enabled)
    .focused($focused)
    .onMoveCommand { direction in
      switch direction {
      case .left, .down: adjust(-5)
      case .right, .up: adjust(5)
      default: break
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Snow intensity")
    .accessibilityValue("\(value)%")
    .accessibilityAdjustableAction { direction in
      switch direction {
      case .increment: adjust(5)
      case .decrement: adjust(-5)
      @unknown default: break
      }
    }
  }
}

// Keep pointer tracking local to the track, even when the background moves the window.
// The enclosing SwiftUI control handles arrow keys and VoiceOver adjustments.
private struct SnowTrack: NSViewRepresentable {
  let track: (CGFloat, Bool) -> Void

  func makeNSView(context: Context) -> TrackView {
    let view = TrackView()
    view.identifier = NSUserInterfaceItemIdentifier("SnowIntensityTrack")
    view.track = track
    return view
  }

  func updateNSView(_ view: TrackView, context: Context) { view.track = track }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: TrackView, context: Context) -> CGSize? {
    proposal.replacingUnspecifiedDimensions()
  }

  final class TrackView: NSView {
    var track: ((CGFloat, Bool) -> Void)?
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { move(event, down: true) }
    override func mouseDragged(with event: NSEvent) { move(event, down: true) }
    override func mouseUp(with event: NSEvent) { move(event, down: false) }

    private func move(_ event: NSEvent, down: Bool) {
      track?(convert(event.locationInWindow, from: nil).x, down)
    }
  }
}
