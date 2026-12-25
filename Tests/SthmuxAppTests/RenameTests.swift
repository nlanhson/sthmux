import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
  private func click(_ count: Int, row: Int) {
    let frame = c.side.rowFrames[row]
    let point = c.side.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: c.window!.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)!
    c.window!.contentView!.superview!.hitTest(point)!.mouseDown(with: event)
    c.drag.end()
  }

  private func rename(_ text: String, _ end: Selector) async {
    click(1, row: 0)
    click(2, row: 0)
    await Bench.settle()
    #expect(c.side.isEditing)
    guard let editor = c.window!.firstResponder as? NSTextView else { return }
    #expect(editor.selectedRange().length == editor.string.count)
    editor.insertText(text, replacementRange: editor.selectedRange())
    editor.doCommand(by: end)
    await Bench.settle()
    #expect(!c.side.isEditing)
    #expect((c.window!.firstResponder as? NSView)?.isDescendant(of: c.views[c.workspace.focusedItem.id]!) == true)
  }

  @Test func doubleClickRenames() async {
    c.run(.newSide)
    await rename("Search", #selector(NSResponder.insertNewline(_:)))
    #expect(c.workspace.sides[0].customName == "Search")
    #expect(c.workspace.active == c.workspace.sides[0].id)
  }

  @Test func escapeKeepsTheOldName() async {
    await rename("Search", #selector(NSResponder.cancelOperation(_:)))
    #expect(c.workspace.sides[0].customName == nil)
  }

  @Test func workInTheTabsDoesNotEndTheRename() async {
    click(2, row: 0)
    c.render()
    await Bench.settle(0.3)
    #expect(c.side.isEditing)
  }

  @Test func returnWithoutTypingKeepsFollowingTheFolder() async {
    click(2, row: 0)
    (c.window!.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    await Bench.settle()
    #expect(!c.side.isEditing)
    #expect(c.workspace.sides[0].customName == nil)
  }

  private func menu(at point: NSPoint) -> NSMenu? {
    let event = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: c.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    return c.window!.contentView!.superview!.hitTest(point)?.menu(for: event)
  }

  private func menu(row: Int) -> NSMenu? {
    let frame = c.side.rowFrames[row]
    return menu(at: c.side.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil))
  }

  private func menu(tab: Int) -> NSMenu? {
    let pane = c.workspace.focusedPane.id, frame = c.stage.tabFrames[pane]![tab]
    return menu(at: c.stage.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil))
  }

  private func type(_ text: String, _ end: Selector = #selector(NSResponder.insertNewline(_:))) async {
    let editor = c.window!.firstResponder as? NSTextView
    #expect(editor?.selectedRange().length == editor?.string.count)
    editor?.insertText(text, replacementRange: editor!.selectedRange())
    editor?.doCommand(by: end)
    await Bench.settle(0.1)
    #expect((c.window!.firstResponder as? NSView)?.isDescendant(of: c.views[c.workspace.focusedItem.id]!) == true)
  }

  @Test func aRightClickRenamesASideTab() async throws {
    c.run(.newSide)
    let active = c.workspace.active
    var shown = try #require(menu(row: 0))
    #expect(shown.items.map(\.title) == ["Rename"])
    shown.performActionForItem(at: 0)
    #expect(c.side.isEditing)
    await type("Search")
    #expect(c.workspace.sides[0].customName == "Search")
    #expect(c.workspace.active == active)
    shown = try #require(menu(row: 0))
    #expect(shown.items.map(\.title) == ["Rename", "Use Automatic Name"])
    shown.performActionForItem(at: 1)
    #expect(c.workspace.sides[0].customName == nil)
  }

  @Test func aRightClickRenamesAPaneTab() async throws {
    let first = c.workspace.focusedItem.id
    c.run(.newItem)
    await Bench.settle()
    let bar = c.stage.panes[c.workspace.focusedPane.id]!.bar, focused = c.workspace.focusedItem.id
    var shown = try #require(menu(tab: 0))
    #expect(shown.items.map(\.title) == ["Rename"])
    shown.performActionForItem(at: 0)
    #expect(bar.isEditing)
    c.render()
    c.focusContent()
    #expect(bar.isEditing)
    await type("Server")
    #expect(!bar.isEditing)
    #expect(c.workspace.items[first]?.customName == "Server")
    #expect(c.title(of: first) == "Server")
    #expect(bar.tabs[0].title == "Server")
    #expect(c.workspace.focusedItem.id == focused)
    shown = try #require(menu(tab: 0))
    #expect(shown.items.map(\.title) == ["Rename", "Use Automatic Name"])
    shown.performActionForItem(at: 1)
    #expect(c.workspace.items[first]?.customName == nil)
  }

  @Test func escapeAndClosingEndAPaneTabRename() async throws {
    let first = c.workspace.focusedItem.id
    c.run(.newItem)
    await Bench.settle()
    let bar = c.stage.panes[c.workspace.focusedPane.id]!.bar
    menu(tab: 0)?.performActionForItem(at: 0)
    await type("Nope", #selector(NSResponder.cancelOperation(_:)))
    #expect(c.workspace.items[first]?.customName == nil)
    menu(tab: 0)?.performActionForItem(at: 0)
    #expect(bar.isEditing)
    c.change { $0.close(first) }
    await Bench.settle(0.1)
    #expect(!bar.isEditing)
    #expect((c.window!.firstResponder as? NSView)?.isDescendant(of: c.views[c.workspace.focusedItem.id]!) == true)
  }

  @Test func clickingAnotherTabFinishesTheRename() async throws {
    c.run(.newSide)
    c.side.edit(c.workspace.sides[0].id)
    (c.window!.firstResponder as? NSTextView)?.insertText("Search", replacementRange: NSRange(location: 0, length: 99))
    click(1, row: 1)
    await Bench.settle(0.1)
    #expect(!c.side.isEditing)
    #expect(c.workspace.sides[0].customName == "Search")
    #expect((c.window!.firstResponder as? NSView)?.isDescendant(of: c.views[c.workspace.focusedItem.id]!) == true)
  }
}
