import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

enum Click {
  static func middle(in window: NSWindow, from start: NSPoint, to end: NSPoint) {
    window.alphaValue = 0
    window.orderBack(nil)
    for (type, spot) in [(NSEvent.EventType.otherMouseDown, start), (.otherMouseUp, end)] {
      let event = NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!.cgEvent!
      event.setIntegerValueField(.mouseEventButtonNumber, value: 2)
      NSApp.sendEvent(NSEvent(cgEvent: event)!)
    }
    window.orderOut(nil)
    window.alphaValue = 1
  }
}

extension WindowTests {
  private func rects(_ part: CGFloat) -> [CGRect] {
    c.stage.panes.values.map { pane in
      let (from, to) = (pane.motion ?? pane.frame, pane.frame), mix = { (a: CGFloat, b: CGFloat) in a + (b - a) * part }
      return CGRect(x: mix(from.minX, to.minX), y: mix(from.minY, to.minY), width: mix(from.width, to.width), height: mix(from.height, to.height))
        .offsetBy(dx: c.stage.frame.minX, dy: c.stage.frame.minY)
    }
  }

  private func hasNoHoles(from left: (CGFloat) -> CGFloat) -> Bool {
    let root = c.window!.contentView!.bounds
    return [0, 0.3, 0.6, 1].allSatisfy { part in
      let all = rects(part).map { $0.insetBy(dx: -1.01, dy: -1.01) }
      return stride(from: left(part) + 2, to: root.width - 2, by: 9).allSatisfy { x in
        stride(from: c.stage.frame.minY + 2, to: root.height - 2, by: 9).allSatisfy { y in all.contains { $0.contains(CGPoint(x: x, y: y)) } }
      }
    }
  }

  @Test func splittingLeavesNoHoles() {
    for edge in [Edge.right, .bottom, .left, .top] {
      c.run(.split(edge))
      #expect(c.stage.panes.values.contains { $0.motion != nil })
      #expect(hasNoHoles { _ in SidePanel.usual })
    }
  }

  @Test func theSidePanelLeavesNoHoles() async {
    c.run(.split(.right))
    c.run(.split(.bottom))
    await Bench.settle(0.3)
    c.run(.toggleSide)
    #expect(c.stage.panes.values.allSatisfy { $0.motion != nil })
    #expect(hasNoHoles { SidePanel.usual * (1 - $0) })
    #expect(!c.side.isHidden)
    await Bench.settle(0.3)
    #expect(c.side.isHidden)
    #expect(c.stage.panes.values.allSatisfy { $0.motion == nil })
    c.run(.toggleSide)
    #expect(hasNoHoles { SidePanel.usual * $0 })
    #expect(!c.side.isHidden)
  }

  @Test func theSidePanelIsDrawnWhileItMoves() async {
    c.run(.toggleSide)
    #expect(c.side.visibleRect.contains(c.side.bounds))
    #expect(Motion.end(of: c.side)?.minX == -SidePanel.usual)
    c.run(.toggleSide)
    #expect(c.side.visibleRect.contains(c.side.bounds))
    #expect(Motion.end(of: c.side)?.minX == 0)
    await Bench.settle(0.3)
    #expect(!c.side.isHidden)
    #expect(c.side.layer?.animationKeys()?.isEmpty != false)
    c.run(.toggleSide)
    await Bench.settle(0.3)
    #expect(c.side.isHidden)
    #expect(c.side.layer?.animationKeys()?.isEmpty != false)
    c.run(.toggleSide)
    #expect(c.side.visibleRect.contains(c.side.bounds))
    #expect(Motion.start(of: c.side)?.minX == -SidePanel.usual)
  }

  @Test func nothingShinesThroughASolidWindow() {
    #expect(c.theme.opacity == 1)
    #expect(c.window?.backgroundColor == c.theme.back)
  }

  @Test func theBarFillsAShrinkingPane() {
    c.run(.split(.right))
    let shrinking = c.stage.panes.values.filter { ($0.motion?.width ?? 0) > $0.frame.width }
    #expect(shrinking.count == 1)
    #expect(shrinking.allSatisfy { $0.bar.reach >= $0.motion!.width })
  }

  @Test func quickTogglesEndRight() async {
    for _ in 0..<5 { c.run(.toggleSide) }
    await Bench.settle(0.4)
    #expect(c.side.isHidden)
    #expect(c.stage.frame.minX == 0)
  }

  @Test func otherUpdatesDoNotCutAnAnimation() {
    c.run(.split(.right))
    let moving = c.stage.panes.values.filter { $0.motion != nil }.count
    c.render()
    c.window!.contentView!.needsLayout = true
    c.window!.contentView!.layoutSubtreeIfNeeded()
    #expect(moving == 2)
    #expect(c.stage.panes.values.filter { $0.motion != nil }.count == moving)
    c.run(.toggleSide)
    c.render()
    c.window!.contentView!.needsLayout = true
    c.window!.contentView!.layoutSubtreeIfNeeded()
    #expect(!c.side.isHidden)
    #expect(c.stage.panes.values.allSatisfy { $0.motion != nil })
  }

  @Test func aNewTerminalHasItsColorBeforeItDraws() async {
    let pane = c.stage.panes[c.workspace.focusedPane.id]!
    for _ in 0..<100 where pane.isCovered { await Bench.settle(0.01) }
    c.run(.newItem)
    #expect(pane.isCovered)
    for _ in 0..<100 where pane.isCovered { await Bench.settle(0.01) }
    #expect(!pane.isCovered)
    #expect(pane.content?.layer?.contents != nil)
    c.change { $0.cycleItem(by: 1) }
    #expect(!pane.isCovered)
  }

  @Test func aNewTabGrowsInTheBar() async {
    let bar = c.stage.panes[c.workspace.focusedPane.id]!.bar
    await Bench.settle(0.2)
    c.run(.newItem)
    #expect(bar.tabFrames.count == 2)
    #expect(bar.tabMotions[1]?.width == 0)
    #expect(bar.tabMotions[1]?.minX == bar.tabFrames[0].maxX)
    await Bench.settle(0.3)
    #expect(bar.tabMotions.allSatisfy { $0 == nil })
  }

  @Test func middleClickClosesATab() async {
    c.run(.newItem)
    let first = c.workspace.focusedPane.items[0], bar = c.stage.panes[c.workspace.focusedPane.id]!.bar
    let send = { [c] (x: CGFloat, end: CGFloat) in
      Click.middle(in: c.window!, from: bar.convert(NSPoint(x: x, y: 14), to: nil), to: bar.convert(NSPoint(x: end, y: 14), to: nil))
    }
    let tabs = bar.tabFrames
    send(tabs[0].midX, tabs[1].midX)
    #expect(c.workspace.items.count == 2)
    for _ in 0..<100 where !(c.views[first] as! TerminalView).readAllText().contains("❯") { await Bench.settle(0.05) }
    send(tabs[0].midX, tabs[0].midX)
    await Bench.settle(0.1)
    #expect(c.workspace.items[first] == nil)
    #expect(c.workspace.items.count == 1)
  }

  @Test func middleClickClosesASideTab() async {
    c.run(.newSide)
    let first = c.workspace.sides[0].id, frame = c.side.rowFrames[0]
    for (_, view) in c.views { for _ in 0..<100 where !(view as! TerminalView).readAllText().contains("❯") { await Bench.settle(0.05) } }
    let spot = c.side.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
    Click.middle(in: c.window!, from: spot, to: spot)
    await Bench.settle(0.1)
    #expect(c.workspace.sides.map(\.id) == [c.workspace.active])
    #expect(c.workspace.active != first)
  }

  @Test func tabsShowTheFolderAndItsPath() {
    let home = NSHomeDirectory() as NSString, item = c.workspace.focusedItem.id
    c.change { $0.setFolder(home as String, of: item) }
    #expect(c.title(of: item) == home.lastPathComponent)
    #expect(c.hint(of: item) == "~")
    c.change { $0.setFolder(home.appendingPathComponent("projects/sthmux"), of: item) }
    #expect(c.title(of: item) == "sthmux")
    #expect(c.hint(of: item) == "~/projects/sthmux")
    c.titles = { _ in "Fix login" }
    #expect(c.hint(of: item) == "Fix login\n~/projects/sthmux")
  }
}
