import AppKit
import SthmuxCore

final class PaneBar: NSView {
  struct Tab: Equatable {
    var item: ItemID
    var title: String
    var hint = ""
    var dot: Dot
    var selected: Bool
    var isRenamed = false
  }

  static let height = Drops.bar
  static let font = NSFont.systemFont(ofSize: 11, weight: .medium)

  var tabs: [Tab] = [] { didSet { if tabs != oldValue { rebuild(from: oldValue.map(\.item)) } } }
  var isFocused = false { didSet { if isFocused != oldValue { rebuild() } } }
  var theme = Theme(Engine.shared.config) { didSet { rebuild() } }
  var onPress: ((ItemID?, NSEvent?) -> Void)?
  var onMiddle: ((ItemID) -> Void)?
  var onEdit: (() -> Void)?
  var onRename: ((ItemID, String) -> Void)?
  var onRenameEnd: (() -> Void)?
  var showsPencil = false { didSet { if showsPencil != oldValue { rebuild() } } }

  private var views: [ItemID: TabView] = [:]
  private var ordered: [TabView] { tabs.compactMap { views[$0.item] } }
  private let rest = PartView()
  private var scroll: CGFloat = 0
  private var shown: ItemID?
  private var editor: (item: ItemID, field: NameField)?
  private lazy var pencil = PencilView { [weak self] in self?.onEdit?() }

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    pencil.isHidden = true
    addSubview(rest)
    addSubview(pencil)
  }

  required init?(coder: NSCoder) { fatalError() }

  override var isFlipped: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  var isEditing: Bool { editor != nil }

  func edit(_ item: ItemID) {
    editor?.field.end(save: true)
    guard let tab = tabs.first(where: { $0.item == item }) else { return }
    let field = NameField(tab.title, font: Self.font, theme: theme) { [weak self] name in
      self?.editor = nil
      if let name { self?.onRename?(item, name) }
      self?.onRenameEnd?()
    }
    addSubview(field)
    editor = (item, field)
    place()
    window?.makeFirstResponder(field)
  }

  private func rebuild(from old: [ItemID]? = nil) {
    let now = tabs.map(\.item)
    let starts = old.flatMap { old in
      !old.isEmpty && bounds.width > 0 && window != nil && Set(old).isSubset(of: now) ? views.mapValues(Motion.current) : nil
    }
    let restStart = Motion.current(rest)
    let isNew = tabs.first(where: \.selected)?.item != shown
    shown = tabs.first(where: \.selected)?.item
    for (item, view) in views where !now.contains(item) {
      view.removeFromSuperview()
      views[item] = nil
    }
    if let editor, !now.contains(editor.item) { editor.field.end(save: false) }
    for tab in tabs {
      let view = views[tab.item] ?? TabView()
      if view.superview == nil { addSubview(view, positioned: .below, relativeTo: rest) }
      views[tab.item] = view
      view.show(tab, focused: isFocused, theme: theme)
      view.onPress = { [weak self] in self?.onPress?(tab.item, $0) }
      view.onMiddle = { [weak self] in self?.onMiddle?(tab.item) }
      view.makeMenu = { [weak self] in
        NameMenu(isRenamed: tab.isRenamed, rename: { self?.edit(tab.item) }, reset: { self?.onRename?(tab.item, "") })
      }
    }
    rest.show(theme.bar, theme.line, isOpen: false)
    pencil.color = theme.soft
    pencil.isHidden = !showsPencil
    pencil.back = theme.bar
    place(revealing: isNew || old != nil)
    guard let starts else { return }
    var edge: CGFloat = 0
    for (item, view) in zip(now, ordered) {
      let start = starts[item] ?? CGRect(x: edge, y: 0, width: 0, height: Self.height)
      edge = start.maxX
      Motion.slide(view, from: start)
    }
    Motion.slide(rest, from: restStart)
  }

  override func setFrameSize(_ size: NSSize) {
    let changed = size != frame.size
    super.setFrameSize(size)
    if changed { place(revealing: true) }
  }

  private func place(revealing: Bool = false) {
    let room = bounds.width - (showsPencil ? 32 : 0), views = ordered
    let widths = Self.widths(views.map(\.naturalWidth), room: room), all = widths.reduce(0, +)
    if revealing, let index = tabs.firstIndex(where: \.selected) {
      let start = widths[..<index].reduce(0, +)
      scroll = min(max(scroll, start + widths[index] - room), start)
    }
    scroll = min(max(scroll, 0), max(0, all - room)).rounded()
    var x = -scroll
    for (index, (view, width)) in zip(views, widths).enumerated() {
      let frame = NSRect(x: x, y: 0, width: width, height: Self.height)
      if view.frame != frame { view.frame = frame }
      view.hasEdge = index > 0
      x += width
    }
    let frame = NSRect(x: x, y: 0, width: 4_000, height: Self.height)
    if rest.frame != frame { rest.frame = frame }
    rest.hasEdge = !views.isEmpty
    pencil.frame = NSRect(x: bounds.width - 32, y: 0, width: 32, height: Self.height - 1)
    if let editor, let view = self.views[editor.item] {
      let left = view.frame.minX + view.start - 2, high = ceil(editor.field.intrinsicContentSize.height)
      editor.field.frame = NSRect(x: left, y: ((Self.height - high) / 2).rounded(), width: max(48, min(max(view.frame.maxX - left - 6, 110), room - left)), height: high)
    }
  }

  override func scrollWheel(with event: NSEvent) {
    let (x, y) = (event.points(.horizontal), event.points(.vertical))
    scroll -= abs(x) > abs(y) ? x : y
    place()
  }

  static func widths(_ natural: [CGFloat], room: CGFloat) -> [CGFloat] {
    let wanted = natural.map { min(max($0, 48), 220) }
    guard wanted.reduce(0, +) > room else { return wanted }
    var left = room, waiting = wanted.sorted()
    while let small = waiting.first, small <= left / CGFloat(waiting.count) {
      left -= small
      waiting.removeFirst()
    }
    let cap = waiting.isEmpty ? 220 : max(48, (left / CGFloat(waiting.count)).rounded(.down))
    return wanted.map { min($0, cap) }
  }

  var tabFrames: [CGRect] { ordered.map(\.frame) }
  var tabMotions: [CGRect?] { ordered.map(Motion.start) }
  var reach: CGFloat { rest.frame.maxX }
  func isCut(at index: Int) -> Bool { ordered[index].naturalWidth > ordered[index].frame.width }
  func fade(_ item: ItemID?) { for (id, view) in views { view.alphaValue = id == item ? 0.35 : 1 } }

  override func mouseDown(with event: NSEvent) { onPress?(nil, event) }
}

private class PartView: NSView {
  private let base = PassView()
  private let edge = PassView()
  var hasEdge = false { didSet { edge.isHidden = !hasEdge } }

  override init(frame: NSRect) {
    super.init(frame: frame)
    for view in [self, base, edge] { view.wantsLayer = true }
    layer?.masksToBounds = true
    addSubview(base)
    addSubview(edge)
  }

  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }

  func show(_ back: NSColor, _ line: NSColor, isOpen: Bool) {
    layer?.backgroundColor = back.cgColor
    base.layer?.backgroundColor = line.cgColor
    edge.layer?.backgroundColor = line.cgColor
    base.isHidden = isOpen
  }

  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    base.frame = NSRect(x: 0, y: size.height - 1, width: 4_000, height: 1)
    edge.frame = NSRect(x: 0, y: 0, width: 1, height: size.height)
  }
}

private final class TabView: PartView {
  private let dot = DotView(frame: NSRect(x: 10, y: 8.5, width: DotView.size, height: DotView.size))
  private let label = NSTextField(labelWithString: "")
  var onPress: ((NSEvent?) -> Void)?
  var onMiddle: (() -> Void)?
  var makeMenu: (() -> NSMenu)?

  override init(frame: NSRect) {
    super.init(frame: frame)
    label.font = PaneBar.font
    label.lineBreakMode = .byTruncatingTail
    label.cell?.truncatesLastVisibleLine = true
    addSubview(dot)
    addSubview(label)
    setAccessibilityElement(true)
    setAccessibilityRole(.radioButton)
  }

  required init?(coder: NSCoder) { fatalError() }

  func show(_ tab: PaneBar.Tab, focused: Bool, theme: Theme) {
    show(tab.selected ? theme.back : theme.bar, theme.line, isOpen: tab.selected)
    dot.dot = tab.dot
    dot.color = theme.front
    label.stringValue = tab.title
    label.textColor = tab.selected && focused ? theme.front : theme.soft
    toolTip = tab.hint.isEmpty ? tab.title : tab.hint
    setAccessibilityLabel([tab.title, tab.dot.spoken].filter { !$0.isEmpty }.joined(separator: ", "))
    setAccessibilityValue(tab.selected)
    placeLabel()
  }

  var start: CGFloat { dot.dot == .none ? 10 : 10 + DotView.size + 6 }
  var naturalWidth: CGFloat { start + ceil(label.attributedStringValue.size().width) + 4 + 10 }

  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    placeLabel()
  }

  private func placeLabel() {
    let height = ceil(label.intrinsicContentSize.height)
    label.frame = NSRect(x: start - 2, y: ((bounds.height - height) / 2).rounded(), width: max(0, bounds.width - start - 6), height: height)
  }

  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func menu(for event: NSEvent) -> NSMenu? { makeMenu?() }
  override func mouseDown(with event: NSEvent) { onPress?(event) }
  override func otherMouseDown(with event: NSEvent) {}
  override func otherMouseUp(with event: NSEvent) { if isMiddleClick(event) { onMiddle?() } }
  override func accessibilityPerformPress() -> Bool {
    onPress?(nil)
    return true
  }
}

extension NSEvent {
  func points(_ axis: NSUserInterfaceLayoutOrientation) -> CGFloat {
    let delta = axis == .vertical ? scrollingDeltaY : scrollingDeltaX
    return hasPreciseScrollingDeltas ? delta : delta * 14
  }
}

extension NSView {
  func isMiddleClick(_ event: NSEvent) -> Bool { event.buttonNumber == 2 && bounds.contains(convert(event.locationInWindow, from: nil)) }
}

private final class PencilView: NSView {
  var color = NSColor.white { didSet { needsDisplay = true } }
  var back = NSColor.black { didSet { needsDisplay = true } }
  private let action: () -> Void

  init(_ action: @escaping () -> Void) {
    self.action = action
    super.init(frame: .zero)
    toolTip = "Open in your editor"
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Open in your editor")
  }

  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ dirty: NSRect) {
    back.setFill()
    bounds.fill(using: .copy)
    let path = NSBezierPath()
    let points: [(CGFloat, CGFloat)] = [(2, 2), (2.7, 5), (9.5, 11.8), (11.8, 9.5), (5, 2.7)]
    for (index, point) in points.enumerated() {
      let at = NSPoint(x: bounds.midX - 6 + point.0 * 12 / 14, y: bounds.midY - 6 + point.1 * 12 / 14)
      index == 0 ? path.move(to: at) : path.line(to: at)
    }
    path.close()
    path.lineWidth = 1.2
    path.lineJoinStyle = .round
    color.setStroke()
    path.stroke()
  }

  override func mouseDown(with event: NSEvent) {}
  override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { action() } }
  override func accessibilityPerformPress() -> Bool {
    action()
    return true
  }
}
