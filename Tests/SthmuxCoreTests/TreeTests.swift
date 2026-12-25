import CoreGraphics
import Testing
@testable import SthmuxCore

private let term = Item.Kind.terminal(folder: "/a")

@Test func twoPanesShareTheStageWithAOnePointLine() {
  var w = Workspace(folder: "/a")
  let left = w.focusedPane.id
  _ = w.split(left, .right, term)
  let right = w.focusedPane.id
  let stage = CGRect(x: 0, y: 0, width: 1001, height: 600)
  #expect(w.frames(in: stage)[left] == CGRect(x: 0, y: 0, width: 500, height: 600))
  #expect(w.frames(in: stage)[right] == CGRect(x: 501, y: 0, width: 500, height: 600))
  #expect(w.dividers(in: stage).map(\.frame) == [CGRect(x: 500, y: 0, width: 1, height: 600)])
}

@Test func equalizeGivesEveryPaneInARowTheSameWidth() {
  var w = Workspace(folder: "/a")
  _ = w.split(w.focusedPane.id, .right, term)
  _ = w.split(w.focusedPane.id, .right, term)
  w.equalize()
  let widths = w.frames(in: CGRect(x: 0, y: 0, width: 902, height: 600)).values.map(\.width)
  #expect(widths == [300, 300, 300])
}

@Test func equalizeCountsAColumnAsOneInARow() {
  var w = Workspace(folder: "/a")
  let a = w.focusedPane.id
  _ = w.split(a, .right, term)
  _ = w.split(w.focusedPane.id, .bottom, term)
  w.equalize()
  #expect(w.frames(in: CGRect(x: 0, y: 0, width: 1001, height: 601))[a]?.width == 500)
}

@Test func neighborIsTheLastUsedElseTheTopOne() {
  var w = Workspace(folder: "/a")
  let a = w.focusedPane.id
  _ = w.split(a, .right, term)
  let b = w.focusedPane.id
  _ = w.split(b, .bottom, term)
  let c = w.focusedPane.id
  w.focus(a)
  w.focusNeighbor(.right)
  #expect(w.focusedPane.id == c)
  w.focus(b)
  w.focus(a)
  w.focusNeighbor(.right)
  #expect(w.focusedPane.id == b)
  w.focusNeighbor(.left)
  #expect(w.focusedPane.id == a)
  w.focusNeighbor(.left)
  #expect(w.focusedPane.id == a)
}

@Test func resizeMovesTheLineAndStopsAtAHundredPoints() {
  var w = Workspace(folder: "/a")
  let a = w.focusedPane.id
  _ = w.split(a, .right, term)
  let stage = CGRect(x: 0, y: 0, width: 1001, height: 600)
  w.resize(.left, by: 10, in: stage)
  #expect(w.frames(in: stage)[a]?.width == 490)
  w.resize(.left, by: 5000, in: stage)
  #expect(w.frames(in: stage)[a]?.width == 100)
  w.resize(.right, by: 20, in: stage)
  #expect(w.frames(in: stage)[a]?.width == 120)
  w.resize(.top, by: 20, in: stage)
  #expect(w.frames(in: stage)[a]?.width == 120)
}

@Test func draggingALineFollowsThePointer() {
  var w = Workspace(folder: "/a")
  let a = w.focusedPane.id
  _ = w.split(a, .bottom, term)
  let stage = CGRect(x: 0, y: 0, width: 800, height: 601)
  let line = w.dividers(in: stage)[0]
  #expect(line.axis == .column)
  w.moveDivider(line.split, to: CGPoint(x: 10, y: 200), in: stage)
  #expect(w.frames(in: stage)[a]?.height == 200)
  w.moveDivider(line.split, to: CGPoint(x: 10, y: 5), in: stage)
  #expect(w.frames(in: stage)[a]?.height == 100)
}

@Test func aTinyStageStillGivesEveryPaneAFrame() {
  var w = Workspace(folder: "/a")
  _ = w.split(w.focusedPane.id, .right, term)
  let frames = w.frames(in: CGRect(x: 0, y: 0, width: 60, height: 20))
  #expect(frames.count == 2)
  #expect(frames.values.allSatisfy { $0.width >= 0 && $0.maxX <= 60 })
}
