import AppKit

enum Dot: Equatable { case none, idle, working, done }

final class DotView: NSView {
  static let size: CGFloat = 11
  private static let stroke: CGFloat = 1.4
  private static let working = NSHashTable<DotView>.weakObjects()
  private static var timer: Timer?
  private static var flipped = false

  var color = NSColor.white { didSet { if color != oldValue { needsDisplay = true } } }
  var dot = Dot.none {
    didSet {
      guard dot != oldValue else { return }
      isHidden = dot == .none
      needsDisplay = true
      watch()
    }
  }

  override func viewDidMoveToWindow() { watch() }

  private func watch() {
    if dot == .working, window != nil { Self.working.add(self) } else { Self.working.remove(self) }
    Self.keepTime()
  }

  private static func keepTime() {
    let needed = working.count > 0 && !Motion.isReduced
    if needed, timer == nil {
      timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
        flipped.toggle()
        working.allObjects.forEach { $0.needsDisplay = true }
        if working.count == 0 { keepTime() }
      }
      timer?.tolerance = 0.05
    } else if !needed {
      timer?.invalidate()
      timer = nil
      flipped = false
    }
  }

  private var circle: NSRect {
    let side = Self.size - 1 - Self.stroke
    return NSRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
  }

  var inkBounds: NSRect { circle.insetBy(dx: -Self.stroke / 2, dy: -Self.stroke / 2) }

  override func draw(_ dirty: NSRect) {
    guard dot != .none else { return }
    let ring = NSBezierPath(ovalIn: circle)
    ring.lineWidth = Self.stroke
    (dot == .done ? Theme.blue : color).set()
    ring.stroke()
    if dot == .done { ring.fill() }
    guard dot == .working else { return }
    NSGraphicsContext.saveGraphicsState()
    NSRect(x: Self.flipped ? bounds.midX : bounds.minX, y: bounds.minY, width: bounds.width / 2, height: bounds.height).clip()
    ring.fill()
    NSGraphicsContext.restoreGraphicsState()
  }
}

extension Dot {
  var spoken: String {
    switch self {
    case .none: ""
    case .idle: "nothing new"
    case .working: "working"
    case .done: "needs you"
    }
  }
}
