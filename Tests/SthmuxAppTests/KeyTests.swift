import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
  private static let codes: [String: UInt16] = [
    "j": 38, "k": 40, "i": 34, "l": 37, "d": 2, "t": 17, "n": 45, "w": 13, "b": 11, "z": 6, "u": 32, "1": 18, "2": 19, "3": 20, "9": 25,
    "=": 24, "[": 33, "]": 30, "\t": 48, "\r": 36, "\u{F702}": 123, "\u{F703}": 124, "\u{F701}": 125, "\u{F700}": 126,
  ]
  static let left = "\u{F702}", right = "\u{F703}", up = "\u{F700}"

  @discardableResult
  private func press(_ key: String, _ flags: NSEvent.ModifierFlags) async -> Bool {
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                 windowNumber: c.window!.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                                 isARepeat: false, keyCode: Self.codes[key]!)!
    let used = c.window!.performKeyEquivalent(with: event)
    await Bench.settle(0.05)
    return used
  }

  private var spot: [Int] {
    let side = c.workspace.sides.firstIndex { $0.id == c.workspace.active }!
    let panes = c.workspace.frames(in: c.stage.bounds).sorted { ($0.value.minX, $0.value.minY) < ($1.value.minX, $1.value.minY) }.map(\.key)
    return [side, panes.firstIndex(of: c.workspace.focusedPane.id)!, c.workspace.focusedPane.items.firstIndex(of: c.workspace.focusedItem.id)!]
  }

  @Test func newAndPick() async {
    await press("t", .command)
    #expect(spot == [0, 0, 1])
    await press("n", .command)
    #expect(spot == [1, 0, 0])
    await press("1", .command)
    #expect(spot == [0, 0, 1])
    await press("9", .command)
    #expect(spot == [1, 0, 0])
    await press("1", .command)
    await press("1", .control)
    #expect(spot == [0, 0, 0])
    await press("9", .control)
    #expect(spot == [0, 0, 1])
    await press("\t", .control)
    #expect(spot == [0, 0, 0])
    await press("\t", [.control, .shift])
    #expect(spot == [0, 0, 1])
    await press("]", [.command, .shift])
    #expect(spot == [0, 0, 0])
    await press("[", [.command, .shift])
    #expect(spot == [0, 0, 1])
  }

  @Test func theNextWaitingKeyWorksInATerminal() async {
    let first = c.workspace.focusedItem.id
    await press("n", .command)
    c.nextWaiting = { first }
    #expect(await press("u", [.command, .shift]))
    #expect(c.workspace.focusedItem.id == first)
  }

  @Test func splitAndMove() async {
    await press("d", .command)
    #expect(spot == [0, 1, 0])
    await press("d", [.command, .shift])
    #expect(spot == [0, 2, 0])
    await press("i", .command)
    #expect(spot == [0, 1, 0])
    await press("k", .command)
    #expect(spot == [0, 2, 0])
    await press("j", .command)
    #expect(spot == [0, 0, 0])
    await press("l", .command)
    #expect(spot == [0, 2, 0])
    await press(Self.left, [.command, .option, .function, .numericPad])
    #expect(spot == [0, 0, 0])
    await press("]", .command)
    #expect(spot == [0, 1, 0])
    await press("[", .command)
    #expect(spot == [0, 0, 0])
  }

  @Test func sizes() async {
    await press("d", .command)
    let pane = c.workspace.focusedPane.id
    let width = { c.stage.panes[pane]!.frame.width }
    let half = width()
    await press(Self.left, [.command, .control, .function, .numericPad])
    #expect(width() == half + 10)
    await press("=", [.command, .control])
    #expect(width() == half)
    await press("\r", [.command, .shift])
    #expect(width() == c.stage.bounds.width)
    await press("\r", [.command, .shift])
    #expect(width() == half)
  }

  @Test func sidePanelAndReopen() async {
    await press("b", .command)
    #expect(!c.sideOpen)
    await press("b", .command)
    #expect(c.sideOpen)
    var closed: [Closed] = []
    c.onClose = { closed.append($0) }
    c.reopen = { closed.popLast() }
    for (key, flags) in [("t", [.command, .control]), ("t", [.command, .shift]), ("z", .command)] as [(String, NSEvent.ModifierFlags)] {
      c.run(.newItem)
      c.close(c.workspace.focusedItem.id, asking: false)
      #expect(c.workspace.items.count == 1)
      await press(key, flags)
      #expect(c.workspace.items.count == 2)
      c.close(c.workspace.focusedItem.id, asking: false)
    }
  }

  @Test func closeKeys() async {
    await press("n", .command)
    #expect(c.workspace.sides.count == 2)
    await Bench.settle(1)
    await press("w", .command)
    if c.window!.attachedSheet != nil { c.window!.endSheet(c.window!.attachedSheet!, returnCode: .alertFirstButtonReturn) }
    await Bench.settle()
    #expect(c.workspace.sides.count == 1)
  }

  @Test func leftOutKeysStayQuiet() async {
    let before = c.workspace
    await press("z", [.command, .shift])
    #expect(c.workspace == before)
  }
}
