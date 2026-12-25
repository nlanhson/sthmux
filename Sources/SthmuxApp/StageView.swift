import AppKit
import SthmuxCore

final class StageView: NSView {
  var onDivider: ((UUID, CGPoint) -> Void)?
  var onResize: (() -> Void)?
  var theme = Theme(Engine.shared.config) { didSet { panes.values.forEach { $0.theme = theme } } }

  private(set) var panes: [PaneID: PaneView] = [:]
  private var handles: [HandleView] = []
  private let snap = PassView()
  private let slot = PassView()

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    for (view, radius) in [(snap, 8.0), (slot, 1.0)] {
      view.wantsLayer = true
      view.layer?.cornerRadius = radius
      view.isHidden = true
      addSubview(view)
    }
    snap.layer?.backgroundColor = Theme.blue.withAlphaComponent(0.25).cgColor
    snap.layer?.borderColor = Theme.blue.cgColor
    snap.layer?.borderWidth = 2
    slot.layer?.backgroundColor = Theme.blue.cgColor
  }

  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }

  override func setFrameSize(_ size: NSSize) {
    let changed = size != frame.size
    super.setFrameSize(size)
    if changed { onResize?() }
  }

  func view(for pane: PaneID) -> PaneView {
    if let view = panes[pane] { return view }
    let view = PaneView(pane: pane)
    view.theme = theme
    panes[pane] = view
    return view
  }

  func arrange(_ frames: [PaneID: CGRect], dividers: [Divider], starts: [PaneID: CGRect] = [:]) {
    for (id, view) in panes where frames[id] == nil {
      view.removeFromSuperview()
      panes[id] = nil
    }
    for (id, frame) in frames {
      let view = view(for: id)
      if view.superview !== self { addSubview(view, positioned: .below, relativeTo: handles.first ?? snap) }
      view.place(frame, from: starts[id])
    }
    while handles.count < dividers.count {
      let handle = HandleView()
      handle.onDrag = { [weak self] in self?.onDivider?($0, $1) }
      handles.append(handle)
      addSubview(handle, positioned: .below, relativeTo: snap)
    }
    while handles.count > dividers.count { handles.removeLast().removeFromSuperview() }
    for (handle, divider) in zip(handles, dividers) { handle.show(divider) }
  }

  func slide(from starts: [PaneID: CGRect]) {
    for (id, start) in starts { panes[id].map { $0.place($0.frame, from: start) } }
  }

  var isSnapHidden: Bool { snap.isHidden }
  var isSlotHidden: Bool { slot.isHidden }

  var tabFrames: [PaneID: [CGRect]] {
    panes.mapValues { pane in pane.bar.tabFrames.map { $0.offsetBy(dx: pane.frame.minX, dy: pane.frame.minY) } }
  }

  func showSnap(_ frame: CGRect?) {
    guard let frame else { return snap.isHidden = true }
    if snap.isHidden || Motion.isReduced {
      snap.isHidden = false
      snap.frame = frame
      return
    }
    let layer = snap.layer!, old = layer.presentation()?.frame ?? layer.frame
    guard snap.frame != frame else { return }
    snap.frame = frame
    let anchor = layer.anchorPoint
    let moves: [(String, Any, Any)] = [
      ("position", NSValue(point: NSPoint(x: old.minX + old.width * anchor.x, y: old.minY + old.height * anchor.y)), NSValue(point: layer.position)),
      ("bounds.size", NSValue(size: old.size), NSValue(size: layer.bounds.size)),
    ]
    for (key, from, to) in moves {
      let spring = CASpringAnimation(perceptualDuration: 0.25, bounce: 0.15)
      spring.keyPath = key
      spring.fromValue = from
      spring.toValue = to
      spring.duration = spring.settlingDuration
      layer.add(spring, forKey: key)
    }
  }

  func showSlot(_ point: CGPoint?) {
    slot.isHidden = point == nil
    if let point { slot.frame = NSRect(x: max(0, point.x - 1), y: point.y + 4, width: 2, height: 20) }
  }
}

private final class HandleView: NSView {
  private var divider: Divider?
  var onDrag: ((UUID, CGPoint) -> Void)?

  func show(_ divider: Divider) {
    self.divider = divider
    let frame = divider.axis == .row ? divider.frame.insetBy(dx: -3, dy: 0) : divider.frame.insetBy(dx: 0, dy: -3)
    if self.frame != frame { self.frame = frame }
    window?.invalidateCursorRects(for: self)
  }

  override var mouseDownCanMoveWindow: Bool { false }
  override func resetCursorRects() { addCursorRect(bounds, cursor: divider?.axis == .column ? .rowResize : .columnResize) }
  override func mouseDown(with event: NSEvent) {}
  override func mouseDragged(with event: NSEvent) {
    guard let divider, let superview else { return }
    onDrag?(divider.split, superview.convert(event.locationInWindow, from: nil))
  }
}
