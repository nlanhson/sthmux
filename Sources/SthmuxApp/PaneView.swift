import AppKit
import SthmuxCore

final class PaneView: NSView {
  let pane: PaneID
  let bar = PaneBar(frame: .zero)
  private let clip = BoxView()
  private let holder = NSView()
  private let dim = PassView()
  private let outline = PassView()
  private let edges = [EdgeView(), EdgeView()]
  private let spare = [PassView(), PassView()]
  private(set) var content: NSView?
  private(set) var find: FindBar?

  var isDimmed = false { didSet { dim.isHidden = !isDimmed } }
  var hasOutline = false { didSet { outline.isHidden = !hasOutline } }
  var isFaded = false { didSet { holder.alphaValue = isFaded ? 0.4 : 1 } }
  private(set) var isCovered = false { didSet { paint() } }
  var theme = Theme(Engine.shared.config) { didSet { paint() } }

  init(pane: PaneID) {
    self.pane = pane
    super.init(frame: .zero)
    for view in [self, clip, holder, dim, outline] + spare { view.wantsLayer = true }
    clip.layer?.masksToBounds = true
    outline.layer?.borderColor = Theme.blue.cgColor
    outline.layer?.borderWidth = 2
    outline.layer?.cornerRadius = 6
    dim.isHidden = true
    outline.isHidden = true
    (spare + [holder, dim, bar, outline]).forEach(clip.addSubview)
    ([clip] + edges).forEach(addSubview)
    paint()
  }

  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }

  private func paint() {
    bar.theme = theme
    dim.layer?.backgroundColor = theme.fill.withAlphaComponent(theme.dimming).cgColor
    holder.layer?.backgroundColor = isCovered ? theme.back.cgColor : nil
    spare.forEach { $0.layer?.backgroundColor = theme.back.cgColor }
    edges.forEach { $0.theme = theme }
  }

  func show(_ view: NSView) {
    guard content !== view || view.superview !== holder else { return }
    if content?.superview === holder { content?.removeFromSuperview() }
    content = view
    holder.addSubview(view)
    view.frame = holder.bounds
    cover(view as? TerminalView)
  }

  private func cover(_ terminal: TerminalView?) {
    isCovered = terminal?.hasDrawn == false
    guard isCovered else { return }
    terminal?.whenDrawn { [weak self, weak terminal] in
      if self?.content === terminal { self?.isCovered = false }
    }
  }

  func show(find bar: FindBar?) {
    guard find !== bar || bar?.superview !== (bar == nil ? nil : clip) else { return }
    if find !== bar, find?.superview === clip { find?.removeFromSuperview() }
    find = bar
    if let bar { clip.addSubview(bar, positioned: .below, relativeTo: outline) }
    arrange()
  }

  /* Motion */

  var motion: CGRect? { Motion.start(of: clip).map { CGRect(origin: (Motion.start(of: self) ?? frame).origin, size: $0.size) } ?? Motion.start(of: self) }
  var current: CGRect { CGRect(origin: Motion.current(self).origin, size: Motion.current(clip).size) }

  func place(_ frame: CGRect, from start: CGRect?) {
    if self.frame != frame { self.frame = frame }
    arrange()
    guard let start else { return }
    let origins = (from: start.origin, to: frame.origin)
    Motion.slide(self, from: CGRect(origin: start.origin, size: frame.size))
    Motion.slide(clip, from: CGRect(origin: .zero, size: start.size), under: origins)
    Motion.slide(edges[0], from: CGRect(x: -1, y: -1, width: 1, height: start.height + 1), under: origins)
    Motion.slide(edges[1], from: CGRect(x: 0, y: -1, width: start.width, height: 1), under: origins)
  }

  private func arrange() {
    let size = frame.size, far: CGFloat = 4_000
    clip.frame = bounds
    bar.frame = NSRect(x: 0, y: 0, width: size.width, height: PaneBar.height)
    let body = NSRect(x: 0, y: PaneBar.height, width: size.width, height: max(0, size.height - PaneBar.height))
    if holder.frame != body { holder.frame = body }
    if let content, content.superview === holder, content.frame != holder.bounds { content.frame = holder.bounds }
    dim.frame = NSRect(x: 0, y: PaneBar.height, width: far, height: far)
    spare[0].frame = NSRect(x: size.width, y: PaneBar.height, width: far, height: far)
    spare[1].frame = NSRect(x: 0, y: size.height, width: size.width, height: far)
    let width = min(FindBar.size.width, max(0, size.width - 16))
    find?.frame = NSRect(x: size.width - width - 8, y: PaneBar.height + 8, width: width, height: FindBar.size.height)
    outline.frame = NSRect(origin: .zero, size: size).insetBy(dx: min(2, size.width / 2), dy: min(2, size.height / 2))
    edges[0].frame = NSRect(x: -1, y: -1, width: 1, height: size.height + 1)
    edges[1].frame = NSRect(x: 0, y: -1, width: size.width, height: 1)
    edges[0].isHidden = frame.minX <= 0
    edges[1].isHidden = frame.minY <= 0
  }
}

private final class BoxView: NSView {
  override var isFlipped: Bool { true }
}

final class PassView: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class EdgeView: NSView {
  private let line = CALayer()
  var theme = Theme(Engine.shared.config) { didSet { paint() } }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.addSublayer(line)
    line.frame = CGRect(x: 0, y: 0, width: 8_000, height: 8_000)
    layer?.masksToBounds = true
  }

  required init?(coder: NSCoder) { fatalError() }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  private func paint() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer?.backgroundColor = theme.back.cgColor
    line.backgroundColor = theme.line.cgColor
    CATransaction.commit()
  }
}
