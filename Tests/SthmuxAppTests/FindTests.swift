import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

@MainActor @Test(arguments: [(1, 7, "2 of 7"), (nil, 7, "7"), (0, 0, "None"), (nil, 0, "None"), (nil, nil, "")] as [(Int?, Int?, String)])
func theCountIsShort(selected: Int?, total: Int?, text: String) { #expect(FindBar.count(selected, total) == text) }

extension WindowTests {
@MainActor
@Suite(.serialized)
final class FindTests {
  let c: WindowController
  let folder = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)")

  init() throws {
    c = Bench.controller()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  private var item: ItemID { c.workspace.focusedItem.id }
  private var bar: FindBar? { c.finds[item] }

  private func press(_ key: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) async {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 1, windowNumber: c.window!.windowNumber, context: nil,
                                 characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
    _ = c.window!.performKeyEquivalent(with: event)
    await Bench.settle(0.1)
  }

  private func type(_ text: String) {
    let editor = c.window!.firstResponder as? NSTextView
    editor?.selectAll(nil)
    editor?.insertText(text, replacementRange: editor!.selectedRange())
  }

  private func shows(_ text: String) async -> String {
    for _ in 0..<40 where bar?.countText != text { await Bench.settle(0.05) }
    return bar?.countText ?? "no bar"
  }

  private func steps() async {
    await press("f", 3, .command)
    #expect(bar != nil)
    #expect((c.window!.firstResponder as? NSView)?.isDescendant(of: bar!) == true)
    type("zebra")
    let all = await shows("1 of 3")
    #expect(["1 of 3", "3"].contains(all), "\(all)")
    await press("g", 5, .command)
    let next = await shows("2 of 3")
    #expect(next == (all == "3" ? "1 of 3" : "2 of 3"), "first \(all), then \(next)")
    await press("g", 5, [.command, .shift])
    #expect(await shows(all == "3" ? "3 of 3" : "1 of 3") == (all == "3" ? "3 of 3" : "1 of 3"))
    type("nothing here")
    #expect(await shows("None") == "None")
    (c.window!.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
    await Bench.settle(0.1)
    #expect(bar == nil)
    #expect((c.window!.firstResponder as? NSView)?.isDescendant(of: c.views[item]!) == true)
  }

  @Test func inATerminal() async {
    let view = c.views[item] as! TerminalView
    for _ in 0..<100 where !view.readAllText().contains("❯") { await Bench.settle(0.1) }
    view.perform("text:printf 'ze%s\\\\n' bra bra x bra\\r")
    for _ in 0..<60 where view.readAllText().components(separatedBy: "zebra").count < 4 { await Bench.settle(0.1) }
    #expect(view.readAllText().components(separatedBy: "zebra").count == 4)
    await steps()
  }

  @Test func inAReader() async throws {
    let file = folder.appending(path: "a.md")
    try "# Zebra\n\nze**bra** and more\n\n- a zebra\n- ze\n- bra\n".write(to: file, atomically: true, encoding: .utf8)
    c.follow(file.path, from: item)
    let reader = c.workspace.items.values.first { $0.isReader }!.id
    c.change { $0.select(reader) }
    await Bench.settle(0.5)
    await steps()
  }

  @Test func theBarStaysWithItsTab() async {
    await press("f", 3, .command)
    let first = item
    #expect(c.stage.panes[c.workspace.focusedPane.id]?.find === bar)
    c.run(.newItem)
    #expect(c.stage.panes[c.workspace.focusedPane.id]?.find == nil)
    #expect((c.window!.firstResponder as? NSView) === c.views[item])
    c.change { $0.select(first) }
    #expect(c.stage.panes[c.workspace.focusedPane.id]?.find === bar)
    c.close(first, asking: false)
    #expect(c.finds.isEmpty)
  }

  @Test func shortcutsStillWorkInTheBar() async {
    await press("f", 3, .command)
    await press("t", 17, .command)
    #expect(c.workspace.items.count == 2)
    #expect(c.finds.count == 1)
  }
}
}
