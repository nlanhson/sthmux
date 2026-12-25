import AppKit
import SthmuxCore

final class SideList: NSView, NSTextFieldDelegate {
  struct Row: Equatable {
    var side: SideID
    var name: String
    var dot: Dot
    var selected: Bool
  }

  static let rowHeight: CGFloat = 28
  private static let edge: CGFloat = 8

  var rows: [Row] = [] {
    didSet {
      guard rows != oldValue else { return }
      rebuild()
      if let shown = rows.firstIndex(where: \.selected), rows[shown].side != oldValue.first(where: \.selected)?.side { reveal(shown) }
      guard !oldValue.isEmpty else { return }
      for (view, row) in zip(views, rows) where !oldValue.contains(where: { $0.side == row.side }) { Motion.fade(view) }
    }
  }
  var theme = Theme(Engine.shared.config) { didSet { rebuild() } }
  var onPress: ((SideID, NSEvent?) -> Void)?
  var onMiddle: ((SideID) -> Void)?
  var onRename: ((SideID, String) -> Void)?
  var onRenameEnd: (() -> Void)?

  private var views: [RowView] = []
  private let mark = NSView()
  private var editor: (side: SideID, field: NSTextField)?
  private var scroll: CGFloat = 0

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    clipsToBounds = true
    mark.wantsLayer = true
    mark.layer?.cornerRadius = 1
    mark.layer?.backgroundColor = Theme.blue.cgColor
    mark.isHidden = true
    addSubview(mark)
  }

  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }
  var isEditing: Bool { editor != nil }

  private func rebuild() {
    while views.count < rows.count {
      let view = RowView()
      views.append(view)
      addSubview(view, positioned: .below, relativeTo: mark)
    }
    while views.count > rows.count { views.removeLast().removeFromSuperview() }
    if let editor, !rows.contains(where: { $0.side == editor.side }) { endEditing(save: false) }
    place()
    for (index, row) in rows.enumerated() {
      let view = views[index]
      view.show(row, theme: theme)
      view.onPress = { [weak self] in
        $0?.clickCount == 2 ? self?.edit(row.side) : self?.onPress?(row.side, $0)
      }
      view.onMiddle = { [weak self] in self?.onMiddle?(row.side) }
    }
    needsDisplay = true
  }

  override func setFrameSize(_ size: NSSize) {
    let changed = size != frame.size
    super.setFrameSize(size)
    guard changed else { return }
    place()
    needsDisplay = true
  }

  private func place() {
    scroll = min(max(scroll, 0), max(0, 2 * Self.edge + CGFloat(rows.count) * Self.rowHeight - bounds.height))
    for (view, frame) in zip(views, rowFrames) where view.frame != frame { view.frame = frame }
    if let editor, let index = rows.firstIndex(where: { $0.side == editor.side }) { editor.field.frame = fieldFrame(index) }
  }

  private func scroll(by points: CGFloat) {
    scroll += points
    place()
  }

  private func reveal(_ index: Int) {
    let row = rowFrames[index]
    scroll(by: max(0, row.maxY + Self.edge - bounds.height))
    scroll(by: min(0, rowFrames[index].minY - Self.edge))
  }

  func follow(_ y: CGFloat) {
    if y < 24 { scroll(by: -8) } else if y > bounds.height - 24 { scroll(by: 8) }
  }

  override func scrollWheel(with event: NSEvent) { scroll(by: -event.points(.vertical)) }

  private func fieldFrame(_ index: Int) -> CGRect { rowFrames[index].insetBy(dx: 25, dy: 5) }

  var rowFrames: [CGRect] {
    rows.indices.map { CGRect(x: Self.edge, y: Self.edge + CGFloat($0) * Self.rowHeight - scroll, width: bounds.width - 1 - 2 * Self.edge, height: Self.rowHeight) }
  }

  func showMark(at index: Int?) {
    mark.isHidden = index == nil
    guard let index else { return }
    mark.frame = NSRect(x: Self.edge, y: Self.edge + CGFloat(index) * Self.rowHeight - 1 - scroll, width: bounds.width - 1 - 2 * Self.edge, height: 2)
  }

  func fade(_ side: SideID?) { for (view, row) in zip(views, rows) { view.alphaValue = row.side == side ? 0.35 : 1 } }

  override func draw(_ dirty: NSRect) {
    theme.back.setFill()
    bounds.fill(using: .copy)
    theme.line.setFill()
    NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill(using: .sourceOver)
  }

  func edit(_ side: SideID) {
    if editor != nil { endEditing(save: true) }
    guard let index = rows.firstIndex(where: { $0.side == side }) else { return }
    reveal(index)
    let field = NSTextField(string: rows[index].name)
    field.font = RowView.font
    field.isBordered = false
    field.focusRingType = .none
    field.drawsBackground = true
    field.backgroundColor = theme.bar.withAlphaComponent(1)
    field.textColor = theme.front
    field.delegate = self
    field.frame = fieldFrame(index)
    addSubview(field)
    editor = (side, field)
    window?.makeFirstResponder(field)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    guard selector == #selector(cancelOperation(_:)) else { return false }
    endEditing(save: false)
    return true
  }

  func controlTextDidEndEditing(_ notification: Notification) { endEditing(save: true) }

  private func endEditing(save: Bool) {
    guard let (side, field) = editor else { return }
    editor = nil
    let name = field.stringValue, old = rows.first { $0.side == side }?.name
    field.removeFromSuperview()
    if save, name != old { onRename?(side, name) }
    onRenameEnd?()
  }
}

private final class RowView: NSView {
  static let font = NSFont.systemFont(ofSize: 13)
  private let dot = DotView(frame: NSRect(x: 8, y: 8.5, width: DotView.size, height: DotView.size))
  private let label = NSTextField(labelWithString: "")
  private var fill = NSColor.clear
  var onPress: ((NSEvent?) -> Void)?
  var onMiddle: (() -> Void)?

  override init(frame: NSRect) {
    super.init(frame: frame)
    label.font = Self.font
    label.lineBreakMode = .byTruncatingTail
    addSubview(dot)
    addSubview(label)
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
  }

  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }

  func show(_ row: SideList.Row, theme: Theme) {
    dot.dot = row.dot
    dot.color = row.selected ? theme.front : theme.soft
    label.stringValue = row.name
    label.textColor = row.selected ? theme.front : theme.soft
    fill = row.selected ? theme.row : .clear
    toolTip = row.name
    setAccessibilityLabel([row.name, row.dot.spoken].filter { !$0.isEmpty }.joined(separator: ", "))
    placeLabel()
  }

  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    placeLabel()
  }

  private func placeLabel() {
    let height = ceil(label.intrinsicContentSize.height)
    label.frame = NSRect(x: 25, y: ((bounds.height - height) / 2).rounded(), width: max(0, bounds.width - 33), height: height)
    needsDisplay = true
  }

  override func draw(_ dirty: NSRect) {
    fill.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
  }

  override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { onPress?(event) }
  override func otherMouseDown(with event: NSEvent) {}
  override func otherMouseUp(with event: NSEvent) { if isMiddleClick(event) { onMiddle?() } }
  override func accessibilityPerformPress() -> Bool {
    onPress?(nil)
    return true
  }
}
