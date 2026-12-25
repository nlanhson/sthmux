import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
  private func wheel(_ view: NSView, _ points: Int32, sideways: Bool = false) {
    let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: sideways ? 0 : points, wheel2: sideways ? points : 0, wheel3: 0)!
    view.scrollWheel(with: NSEvent(cgEvent: event)!)
  }

  private func seen(_ index: Int) -> Bool { c.side.bounds.contains(c.side.rowFrames[index]) }

  @Test func aLongSideListScrolls() {
    for _ in 0..<39 { c.run(.newSide) }
    #expect(seen(39))
    #expect(!seen(0))
    wheel(c.side, 5_000)
    #expect(seen(0))
    #expect(!seen(39))
    wheel(c.side, -5_000)
    #expect(seen(39))
    #expect(c.side.rowFrames[39].maxY == c.side.bounds.height - 8)
    c.change { $0.selectSide(at: 0) }
    #expect(seen(0))
    wheel(c.side, -300)
    let at = c.side.rowFrames[0].minY
    c.render()
    #expect(c.side.rowFrames[0].minY == at)
    for _ in 0..<35 { c.change { $0.closeSide($0.sides.last!.id) } }
    #expect(c.side.rowFrames[0].minY == 8)
  }

  @Test func aCrowdedBarScrolls() {
    for _ in 0..<39 { c.run(.newItem) }
    let bar = c.stage.panes[c.workspace.focusedPane.id]!.bar
    let seen = { (index: Int) in bar.bounds.contains(bar.tabFrames[index]) }
    #expect(seen(39))
    #expect(!seen(0))
    wheel(bar, 5_000)
    #expect(seen(0))
    wheel(bar, -5_000, sideways: true)
    #expect(seen(39))
    c.change { $0.selectItem(at: 0) }
    #expect(seen(0))
    #expect(bar.tabFrames[0].minX == 0)
    c.change { $0.selectItem(at: 20) }
    #expect(seen(20))
    c.window!.setContentSize(NSSize(width: 600, height: 500))
    #expect(seen(20))
    for _ in 0..<37 { c.change { $0.close($0.focusedItem.id) } }
    #expect(bar.tabFrames[0].minX == 0)
  }

  @Test func draggingToTheEndOfALongListScrollsIt() {
    for _ in 0..<39 { c.run(.newSide) }
    wheel(c.side, 5_000)
    let moved = c.workspace.sides[0].id
    c.drag.begin(.side(moved), at: c.side.convert(NSPoint(x: 60, y: 20), to: nil)) {}
    for step in 0..<200 { c.drag.move(to: c.side.convert(NSPoint(x: 60, y: c.side.bounds.height - 6 - CGFloat(step % 2)), to: nil)) }
    c.drag.end()
    #expect(c.workspace.sides.last?.id == moved)
  }
}
