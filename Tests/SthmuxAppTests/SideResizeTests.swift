import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
  private func send(_ type: NSEvent.EventType, _ x: CGFloat) {
    let point = c.window!.contentView!.convert(NSPoint(x: x, y: 400), to: nil)
    let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: c.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    c.window!.sendEvent(event)
  }

  private func pull(from start: CGFloat, _ stops: [CGFloat], drop: Bool = true) {
    c.window!.alphaValue = 0
    c.window!.orderBack(nil)
    send(.leftMouseDown, start)
    stops.forEach { send(.leftMouseDragged, $0) }
    if drop { send(.leftMouseUp, stops.last ?? start) }
    c.window!.orderOut(nil)
    c.window!.alphaValue = 1
  }

  @Test func theEdgeOfTheSidePanelCanBeDragged() {
    pull(from: 241, [260, 301])
    #expect(c.sideWidth == 300)
    #expect(c.side.frame.width == 300)
    #expect(c.stage.frame.minX == 300)
    #expect(c.stage.frame.maxX == c.window!.contentView!.bounds.width)
    #expect(c.side.rowFrames[0].width == 283)
    pull(from: 299, [900])
    #expect(c.side.frame.width == 480)
    pull(from: 480, [130])
    #expect(c.side.frame.width == 160)
    #expect(c.sideOpen)
  }

  @Test func pullingPastTheSmallestSizeClosesThePanel() async {
    pull(from: 240, [300])
    pull(from: 300, [200, 130, 60])
    #expect(!c.sideOpen)
    #expect(Motion.end(of: c.side)?.maxX == 0)
    await Bench.settle(0.3)
    #expect(c.side.isHidden)
    #expect(c.stage.frame.minX == 0)
    c.run(.toggleSide)
    #expect(c.side.frame.width == 300)
  }

  @Test func pullingBackOpensItAgain() async {
    pull(from: 240, [60, 200])
    await Bench.settle(0.3)
    #expect(c.sideOpen)
    #expect(c.side.frame.width == 200)
    #expect(c.stage.frame.minX == 200)
  }

  @Test func onlyTheEdgeResizes() {
    pull(from: 200, [300])
    pull(from: 260, [300])
    #expect(c.side.frame.width == SidePanel.usual)
    c.run(.toggleSide)
    pull(from: 1, [300])
    #expect(!c.sideOpen)
  }

  @Test func aSmallWindowKeepsRoomForThePanes() {
    c.sideWidth = 480
    let frame = c.window!.frame
    c.window!.setContentSize(NSSize(width: 600, height: 500))
    #expect(c.side.frame.width == 300)
    c.window!.setFrame(frame, display: false)
    #expect(c.side.frame.width == 480)
  }
}
