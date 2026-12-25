import AppKit
import SthmuxCore

final class DragController {
  private unowned let controller: WindowController
  private var cargo: Cargo?
  private var start = NSPoint.zero
  private var drop: Drop?
  private var click: () -> Void = {}
  private var monitor: Any?
  private let label = DragLabel()
  private(set) var isLive = false

  init(_ controller: WindowController) { self.controller = controller }

  func begin(_ cargo: Cargo, with event: NSEvent, click: @escaping () -> Void) {
    begin(cargo, at: event.locationInWindow, click: click)
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp, .keyDown]) { [weak self] event in
      switch event.type {
      case .leftMouseDragged: self?.move(to: event.locationInWindow)
      case .leftMouseUp: self?.end()
      default:
        guard event.keyCode == 53 else { return event }
        self?.cancel()
      }
      return nil
    }
  }

  func begin(_ cargo: Cargo, at point: NSPoint, click: @escaping () -> Void) {
    cancel()
    (self.cargo, start, self.click) = (cargo, point, click)
  }

  func move(to point: NSPoint) {
    guard let cargo else { return }
    if !isLive {
      guard hypot(point.x - start.x, point.y - start.y) > 5 else { return }
      isLive = true
      controller.endZoom()
      controller.fade(cargo)
      controller.window?.contentView?.addSubview(label)
      label.show(controller.label(for: cargo), theme: controller.theme)
    }
    NSCursor.closedHand.set()
    if let root = controller.window?.contentView {
      let at = root.convert(point, from: nil)
      label.setFrameOrigin(NSPoint(x: at.x + 10, y: at.y + 10))
    }
    aim(cargo, point)
  }

  func end() {
    let (cargo, drop, live, click) = (cargo, drop, isLive, click)
    cancel()
    guard let cargo else { return }
    if !live { click() } else if let drop { controller.move(cargo, to: drop) }
  }

  func cancel() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    if isLive {
      controller.fade(nil)
      label.removeFromSuperview()
      NSCursor.arrow.set()
    }
    show(nil, .zero)
    (cargo, drop, isLive, click) = (nil, nil, false, {})
  }

  private func aim(_ cargo: Cargo, _ point: NSPoint) {
    let (side, stage) = (controller.side, controller.stage)
    let inSide = side.convert(point, from: nil), inStage = stage.convert(point, from: nil)
    var next: Drop?
    if controller.sideOpen, side.bounds.contains(inSide) {
      side.follow(inSide.y)
      next = .sideList(at: Drops.listIndex(at: inSide.y, rows: side.rowFrames))
    } else if stage.bounds.contains(inStage) {
      next = Drops.drop(for: cargo, at: inStage, in: controller.workspace, stage: stage.bounds, tabFrames: stage.tabFrames)
    }
    drop = next.flatMap { controller.workspace.allows(cargo, on: $0) ? $0 : nil }
    show(drop, inStage)
  }

  private func show(_ drop: Drop?, _ point: CGPoint) {
    let (side, stage) = (controller.side, controller.stage)
    var row: Int?, slot: CGPoint?, lit: CGRect?
    if let drop {
      lit = Drops.highlight(for: drop, in: controller.workspace, stage: stage.bounds, point: point)
      if case .sideList(let index) = drop { row = index }
      if case .join(let pane, let index) = drop, lit == nil, let frame = stage.panes[pane]?.frame {
        let tabs = stage.tabFrames[pane] ?? []
        slot = CGPoint(x: index < tabs.count ? tabs[index].minX : tabs.last?.maxX ?? frame.minX, y: frame.minY)
      }
    }
    side.showMark(at: row)
    stage.showSlot(slot)
    stage.showSnap(lit)
  }
}

private final class DragLabel: NSView {
  private let dot = DotView(frame: .zero)
  private let text = NSTextField(labelWithString: "")

  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func show(_ label: (text: String, dot: Dot), theme: Theme) {
    if subviews.isEmpty {
      wantsLayer = true
      layer?.cornerRadius = 6
      shadow = NSShadow()
      layer?.shadowOpacity = 0.4
      layer?.shadowRadius = 9
      layer?.shadowOffset = CGSize(width: 0, height: 4)
      text.font = PaneBar.font
      addSubview(dot)
      addSubview(text)
    }
    layer?.backgroundColor = theme.bar.withAlphaComponent(1).cgColor
    dot.dot = label.dot
    dot.color = theme.front
    text.stringValue = label.text
    text.textColor = theme.front
    let size = text.intrinsicContentSize, left: CGFloat = label.dot == .none ? 10 : 10 + DotView.size + 6
    dot.frame = NSRect(x: 10, y: 8.5, width: DotView.size, height: DotView.size)
    text.frame = NSRect(x: left - 2, y: ((28 - size.height) / 2).rounded(), width: min(size.width, 220), height: size.height)
    setFrameSize(NSSize(width: text.frame.maxX + 8, height: 28))
  }
}
