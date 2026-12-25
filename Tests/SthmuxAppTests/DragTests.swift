import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
  private func inStage(_ x: CGFloat, _ y: CGFloat) -> NSPoint { c.stage.convert(NSPoint(x: x, y: y), to: nil) }
  private func inSide(_ y: CGFloat) -> NSPoint { c.side.convert(NSPoint(x: 60, y: y), to: nil) }
  private func drag(_ cargo: Cargo, _ points: [NSPoint], clicked: @escaping () -> Void = {}) {
    c.drag.begin(cargo, at: points[0], click: clicked)
    points.dropFirst().forEach { c.drag.move(to: $0) }
  }

  @Test func aSmallMoveIsAClick() {
    c.run(.newItem)
    let before = c.workspace
    var clicks = 0
    let start = inStage(20, 10)
    drag(.item(c.workspace.focusedItem.id), [start, NSPoint(x: start.x + 3, y: start.y + 3)]) { clicks += 1 }
    #expect(!c.drag.isLive)
    c.drag.end()
    #expect(clicks == 1)
    #expect(c.workspace == before)
  }

  @Test func droppingOnASideSplits() {
    c.run(.newItem)
    let item = c.workspace.focusedItem.id
    var clicks = 0
    drag(.item(item), [inStage(80, 10), inStage(300, 300), inStage(c.stage.bounds.width - 20, 300)]) { clicks += 1 }
    #expect(c.drag.isLive)
    #expect(!c.stage.isSnapHidden)
    c.drag.end()
    #expect(clicks == 0)
    #expect(c.stage.isSnapHidden)
    #expect(c.workspace.frames(in: c.stage.bounds).count == 2)
    #expect(c.workspace.focusedItem.id == item)
  }

  @Test func theBarShowsALineAndNoLitArea() {
    c.run(.split(.right))
    let item = c.workspace.focusedItem.id, first = c.workspace.items(in: c.workspace.active)[0]
    drag(.item(item), [inStage(c.stage.bounds.width / 2 + 20, 10), inStage(200, 200), inStage(5, 10)])
    #expect(c.stage.isSnapHidden)
    #expect(!c.stage.isSlotHidden)
    c.drag.end()
    #expect(c.stage.isSlotHidden)
    #expect(c.workspace.focusedPane.items == [item, first])
  }

  @Test func escapeChangesNothing() {
    c.run(.split(.right))
    let before = c.workspace
    drag(.item(c.workspace.focusedItem.id), [inStage(500, 10), inStage(300, 300), inStage(20, 300)])
    c.drag.cancel()
    #expect(c.workspace == before)
    #expect(c.stage.isSnapHidden)
    c.drag.end()
    #expect(c.workspace == before)
  }

  @Test func lettingGoOutsideChangesNothing() {
    c.run(.split(.right))
    let before = c.workspace
    drag(.item(c.workspace.focusedItem.id), [inStage(500, 10), inStage(300, 300), NSPoint(x: -300, y: -300)])
    c.drag.end()
    #expect(c.workspace == before)
  }

  @Test func theSideListTakesATabAndReorders() {
    c.run(.newItem)
    let item = c.workspace.focusedItem.id
    drag(.item(item), [inStage(80, 10), inStage(20, 100), inSide(300)])
    c.drag.end()
    #expect(c.workspace.sides.count == 2)
    #expect(c.workspace.active == c.workspace.sides[1].id)
    let first = c.workspace.sides[0].id
    drag(.side(first), [inSide(20), inSide(40), inSide(300)])
    c.drag.end()
    #expect(c.workspace.sides[1].id == first)
    #expect(c.workspace.focusedItem.id == item)
  }

  @Test func aSideTabOpensOnReleaseSoItCanBeDraggedIn() {
    c.run(.newSide)
    let hidden = c.workspace.sides[0].id, shown = c.workspace.active
    drag(.side(hidden), [inSide(20), inStage(100, 100), inStage(c.stage.bounds.width / 2, 300)])
    #expect(c.workspace.active == shown)
    c.drag.end()
    #expect(c.workspace.sides.count == 1)
    #expect(c.workspace.focusedPane.items.count == 2)
  }

  @Test func aWholePaneMovesByItsBar() {
    c.run(.split(.right))
    c.run(.newItem)
    let pane = c.workspace.focusedPane.id
    drag(.pane(pane), [inStage(800, 10), inStage(300, 300), inStage(200, c.stage.bounds.height - 10)])
    c.drag.end()
    #expect(c.workspace.panes[pane]?.items.count == 2)
    #expect(c.workspace.dividers(in: c.stage.bounds).map(\.axis) == [.column])
  }

  @Test func aLoneTabCannotBeMovedToTheList() {
    let before = c.workspace
    drag(.item(c.workspace.focusedItem.id), [inStage(20, 10), inStage(200, 200), inSide(300)])
    c.drag.end()
    #expect(c.workspace == before)
  }

  @Test func draggingEndsTheZoom() {
    c.run(.split(.right))
    c.run(.newItem)
    c.run(.zoom)
    drag(.item(c.workspace.focusedItem.id), [inStage(80, 10), inStage(300, 300), inStage(20, 300)])
    #expect(c.stage.panes.count == 2)
    c.drag.end()
    #expect(c.stage.panes.count == 3)
  }

  private func send(_ type: NSEvent.EventType, _ point: NSPoint) {
    let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: c.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    if type == .leftMouseDown { c.window!.contentView!.superview!.hitTest(point)!.mouseDown(with: event) } else { NSApp.sendEvent(event) }
  }

  @Test func realMouseEventsDragATab() async {
    c.run(.newItem)
    await Bench.settle(0.05)
    let item = c.workspace.focusedItem.id, tab = c.stage.tabFrames[c.workspace.focusedPane.id]![1]
    send(.leftMouseDown, inStage(tab.midX, tab.midY))
    send(.leftMouseDragged, inStage(300, 300))
    #expect(c.drag.isLive)
    send(.leftMouseDragged, inStage(c.stage.bounds.width - 10, 300))
    #expect(!c.stage.isSnapHidden)
    send(.leftMouseUp, inStage(c.stage.bounds.width - 10, 300))
    #expect(!c.drag.isLive)
    #expect(c.stage.panes.count == 2)
    #expect(c.workspace.focusedItem.id == item)
  }

  @Test func realMouseEventsPickATab() async {
    c.run(.newItem)
    await Bench.settle(0.05)
    let tab = c.stage.tabFrames[c.workspace.focusedPane.id]![0], first = c.workspace.focusedPane.items[0]
    send(.leftMouseDown, inStage(tab.midX, tab.midY))
    send(.leftMouseUp, inStage(tab.midX, tab.midY))
    #expect(c.workspace.focusedItem.id == first)
  }
}
