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
}
