import AppKit

final class NameField: NSTextField, NSTextFieldDelegate {
  private let old: String
  private var onEnd: ((String?) -> Void)?

  init(_ name: String, font: NSFont, theme: Theme, onEnd: @escaping (String?) -> Void) {
    (old, self.onEnd) = (name, onEnd)
    super.init(frame: .zero)
    stringValue = name
    self.font = font
    isBordered = false
    focusRingType = .none
    drawsBackground = true
    backgroundColor = theme.bar.withAlphaComponent(1)
    textColor = theme.front
    usesSingleLineMode = true
    cell?.isScrollable = true
    delegate = self
  }

  required init?(coder: NSCoder) { fatalError() }

  func end(save: Bool) {
    guard let onEnd else { return }
    self.onEnd = nil
    let name = save && stringValue != old ? stringValue : nil
    removeFromSuperview()
    onEnd(name)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    guard selector == #selector(cancelOperation(_:)) else { return false }
    end(save: false)
    return true
  }

  func controlTextDidEndEditing(_ notification: Notification) { end(save: true) }
}

final class NameMenu: NSMenu {
  private let rename, reset: () -> Void

  init(isRenamed: Bool, rename: @escaping () -> Void, reset: @escaping () -> Void) {
    (self.rename, self.reset) = (rename, reset)
    super.init(title: "")
    addItem(withTitle: "Rename", action: #selector(pickRename), keyEquivalent: "").target = self
    if isRenamed { addItem(withTitle: "Use Automatic Name", action: #selector(pickReset), keyEquivalent: "").target = self }
  }

  required init(coder: NSCoder) { fatalError() }
  @objc private func pickRename() { rename() }
  @objc private func pickReset() { reset() }
}
