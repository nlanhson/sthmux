import AppKit
import GhosttyKit
import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
  @Test func aLinkIsFollowedAfterTheEngineIsDone() async throws {
    let file = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString).md")
    try "# Plan".write(to: file, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: file) }
    let view = c.views[c.workspace.focusedItem.id] as! TerminalView, before = c.workspace
    let link = strdup(file.path)!
    defer { free(link) }
    var action = ghostty_action_s()
    action.tag = GHOSTTY_ACTION_OPEN_URL
    action.action.open_url = ghostty_action_open_url_s(kind: GHOSTTY_ACTION_OPEN_URL_KIND_TEXT, url: link, len: UInt(strlen(link)))
    #expect(c.handle(view, action))
    #expect(c.workspace == before)
    memset(link, 65, strlen(link))
    await Bench.settle(0.2)
    #expect(c.workspace.items.values.contains { $0.kind == .reader(path: file.path) })
  }

  @Test func theLineCanBeGrabbedAfterSwitchingSideTabs() {
    c.run(.split(.right))
    c.run(.newSide)
    c.run(.split(.right))
    let grab = { [c] () -> [String] in
      let line = c.workspace.dividers(in: c.stage.bounds)[0].frame
      return [-2.0, 0.5, 2.5].map { String(describing: type(of: c.stage.hitTest(c.stage.superview!.convert(NSPoint(x: line.minX + $0, y: 300), from: c.stage))!)) }
    }
    #expect(grab() == ["HandleView", "HandleView", "HandleView"])
    c.change { $0.selectSide(at: 0) }
    #expect(grab() == ["HandleView", "HandleView", "HandleView"])
    c.run(.split(.bottom))
    #expect(grab() == ["HandleView", "HandleView", "HandleView"])
  }

  @Test func aSecondRenameFinishesTheFirst() async {
    c.run(.newSide)
    let (a, b) = (c.workspace.sides[0].id, c.workspace.sides[1].id)
    c.side.edit(a)
    (c.window!.firstResponder as? NSTextView)?.insertText("First", replacementRange: NSRange(location: 0, length: 99))
    c.side.edit(b)
    await Bench.settle(0.1)
    #expect(c.workspace.sides[0].customName == "First")
    #expect(c.side.isEditing)
    #expect(c.side.subviews.filter { $0 is NSTextField }.count == 1)
    c.change { $0.closeSide(b) }
    #expect(!c.side.isEditing)
    #expect(c.side.subviews.filter { $0 is NSTextField }.isEmpty)
  }

  @Test func aNewTabDoesNotReloadTheConfig() async {
    c.window!.alphaValue = 0
    c.window!.orderBack(nil)
    await Bench.settle(0.3)
    let before = Engine.shared.config
    c.run(.newItem)
    await Bench.settle(0.4)
    #expect(Engine.shared.config === before)
    c.window!.orderOut(nil)
    c.window!.alphaValue = 1
  }

  @Test func aColorChangeInOneTabDoesNotReloadEverything() async {
    let view = c.views[c.workspace.focusedItem.id] as! TerminalView, before = Engine.shared.config
    for name in [NSAppearance.Name.aqua, .darkAqua, .aqua, .darkAqua] {
      view.appearance = NSAppearance(named: name)
      await Bench.settle(0.05)
    }
    #expect(Engine.shared.config === before)
  }

  @Test func manyReloadsAtOnceAreOneReload() async {
    for _ in 0..<24 { c.run(.newSide) }
    let start = Date()
    for _ in 0..<80 { c.run(.reloadConfig) }
    await Bench.settle(0.1)
    #expect(Date().timeIntervalSince(start) < 1.5)
  }

  @Test func veryThinPanesAreFine() {
    let pane = PaneView(pane: UUID())
    for size in [NSSize(width: 2, height: 1), NSSize(width: 0, height: 0), NSSize(width: 3, height: 600)] {
      pane.place(CGRect(origin: .zero, size: size), from: CGRect(x: 0, y: 0, width: 1, height: 1))
      #expect(pane.subviews.flatMap { [$0] + $0.subviews }.allSatisfy { $0.frame.origin.x.isFinite && $0.frame.width.isFinite })
    }
  }
}
