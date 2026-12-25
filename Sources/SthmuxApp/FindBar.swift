import AppKit

final class FindBar: NSView, NSTextFieldDelegate {
  static let size = NSSize(width: 260, height: 28)
  var onText: (String) -> Void = { _ in }
  var onStep: (Int) -> Void = { _ in }
  var onEnd: () -> Void = {}
  var onKey: (NSEvent) -> Bool = { _ in false }
  var onFocus: () -> Void = {} { didSet { field.onFocus = onFocus } }
  var theme = Theme(Engine.shared.config) { didSet { paint() } }
  var selected: Int? { didSet { showCount() } }
  var total: Int? { didSet { showCount() } }
  private let field = FindField()
  private let label = NSTextField(labelWithString: "")

  init() {
    super.init(frame: NSRect(origin: .zero, size: Self.size))
    wantsLayer = true
    layer?.cornerRadius = 6
    layer?.borderWidth = 1
    field.font = .systemFont(ofSize: 13)
    field.placeholderString = "Find"
    field.isBordered = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.cell?.isScrollable = true
    field.delegate = self
    field.setAccessibilityLabel("Find")
    label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    label.alignment = .right
    [field, label].forEach(addSubview)
    paint()
  }

  required init?(coder: NSCoder) { fatalError() }
  override var isFlipped: Bool { true }

  var countText: String { label.stringValue }
  var text: String { field.stringValue }

  static func count(_ selected: Int?, _ total: Int?) -> String {
    guard let total else { return "" }
    if total == 0 { return "None" }
    return selected.map { "\($0 + 1) of \(total)" } ?? "\(total)"
  }

  func start(_ text: String?) {
    if let text, !text.isEmpty { field.stringValue = text }
    window?.makeFirstResponder(field)
    field.currentEditor()?.selectAll(nil)
    if !self.text.isEmpty { onText(self.text) }
  }

  override func layout() {
    super.layout()
    let room = ceil(label.intrinsicContentSize.width)
    label.frame = NSRect(x: bounds.width - 8 - room, y: 7, width: room, height: 14)
    field.frame = NSRect(x: 8, y: 6, width: label.frame.minX - 14, height: 17)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let current = window?.firstResponder as? NSView, current.isDescendant(of: self), onKey(event) { return true }
    return super.performKeyEquivalent(with: event)
  }

  private func paint() {
    layer?.backgroundColor = theme.bar.withAlphaComponent(1).cgColor
    layer?.borderColor = theme.line.cgColor
    field.textColor = theme.front
    label.textColor = theme.soft
  }

  private func showCount() {
    label.stringValue = text.isEmpty ? "" : Self.count(selected, total)
    needsLayout = true
  }

  func controlTextDidChange(_ notification: Notification) {
    (selected, total) = (nil, nil)
    onText(text)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    switch selector {
    case #selector(cancelOperation(_:)): onEnd()
    case #selector(insertNewline(_:)): onStep(NSApp.currentEvent?.modifierFlags.contains(.shift) == true ? -1 : 1)
    default: return false
    }
    return true
  }
}

private final class FindField: NSTextField {
  var onFocus: () -> Void = {}

  override func becomeFirstResponder() -> Bool {
    let done = super.becomeFirstResponder()
    if done { onFocus() }
    return done
  }
}
