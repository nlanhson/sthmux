import CoreGraphics
import Testing
@testable import SthmuxCore

private let stage = CGRect(x: 0, y: 0, width: 1000, height: 600)

private func at(_ x: CGFloat, _ y: CGFloat, _ w: Workspace, _ cargo: Cargo, tabs: [PaneID: [CGRect]] = [:]) -> Drop? {
  Drops.drop(for: cargo, at: CGPoint(x: x, y: y), in: w, stage: stage, tabFrames: tabs)
}

private func onePaneAndASideTab() -> (Workspace, PaneID, Cargo) {
  var w = Workspace(folder: "/a")
  let pane = w.focusedPane.id
  _ = w.addSide(.terminal(folder: "/b"))
  let other = w.active
  w.selectSide(at: 0)
  return (w, pane, .side(other))
}

@Test(arguments: [
  (100.0, 300.0, Edge.left), (900, 300, .right), (500, 60, .top), (500, 580, .bottom),
  (10, 35, .left), (990, 590, .right),
])
func theOuterQuarterIsASide(x: Double, y: Double, edge: Edge) {
  let (w, pane, cargo) = onePaneAndASideTab()
  #expect(at(x, y, w, cargo) == .edge(pane, edge))
}

@Test func theMiddleJoinsAtTheEnd() {
  let (w, pane, cargo) = onePaneAndASideTab()
  #expect(at(500, 300, w, cargo) == .join(pane, at: 1))
}

@Test func theBarJoinsAtTheClosestSpot() {
  var (w, pane, cargo) = onePaneAndASideTab()
  _ = w.addItem(.terminal(folder: "/a"), to: pane)
  let tabs = [pane: [CGRect(x: 0, y: 0, width: 100, height: 28), CGRect(x: 100, y: 0, width: 100, height: 28)]]
  #expect(at(40, 10, w, cargo, tabs: tabs) == .join(pane, at: 0))
  #expect(at(60, 10, w, cargo, tabs: tabs) == .join(pane, at: 1))
  #expect(at(700, 10, w, cargo, tabs: tabs) == .join(pane, at: 2))
}

@Test func sidesAreAtLeastEightyPoints() {
  var (w, _, cargo) = onePaneAndASideTab()
  let small = CGRect(x: 0, y: 0, width: 240, height: 600)
  let pane = w.focusedPane.id
  #expect(Drops.drop(for: cargo, at: CGPoint(x: 79, y: 300), in: w, stage: small, tabFrames: [:]) == .edge(pane, .left))
  #expect(Drops.drop(for: cargo, at: CGPoint(x: 120, y: 300), in: w, stage: small, tabFrames: [:]) == .join(pane, at: 1))
  w.selectSide(at: 1)
  #expect(at(500, 300, w, cargo) == nil)
}

@Test func aLoneTabHasNowhereToGoInItsOwnPane() {
  var w = Workspace(folder: "/a")
  let pane = w.focusedPane.id
  let item = w.focusedItem.id
  #expect(at(100, 300, w, .item(item)) == nil)
  #expect(at(500, 300, w, .item(item)) == nil)
  #expect(at(100, 300, w, .pane(pane)) == nil)
  let second = w.addItem(.terminal(folder: "/a"), to: pane)
  #expect(at(100, 300, w, .item(second)) == .edge(pane, .left))
  #expect(at(500, 300, w, .item(second)) == nil)
}

@Test func outsideTheStageIsNoDrop() {
  let (w, _, cargo) = onePaneAndASideTab()
  #expect(at(-5, 300, w, cargo) == nil)
  #expect(at(500, 700, w, cargo) == nil)
}

@Test func theLitAreaMatchesTheDrop() {
  let (w, pane, _) = onePaneAndASideTab()
  let middle = CGPoint(x: 500, y: 300)
  #expect(Drops.highlight(for: .edge(pane, .right), in: w, stage: stage, point: middle) == CGRect(x: 504, y: 4, width: 492, height: 592))
  #expect(Drops.highlight(for: .edge(pane, .top), in: w, stage: stage, point: middle) == CGRect(x: 4, y: 4, width: 992, height: 292))
  #expect(Drops.highlight(for: .join(pane, at: 1), in: w, stage: stage, point: middle) == CGRect(x: 4, y: 4, width: 992, height: 592))
  #expect(Drops.highlight(for: .join(pane, at: 1), in: w, stage: stage, point: CGPoint(x: 500, y: 10)) == nil)
}

@Test func listSpotIsTheClosestGap() {
  let rows = [CGRect(x: 0, y: 8, width: 100, height: 28), CGRect(x: 0, y: 36, width: 100, height: 28)]
  #expect(Drops.listIndex(at: 10, rows: rows) == 0)
  #expect(Drops.listIndex(at: 30, rows: rows) == 1)
  #expect(Drops.listIndex(at: 500, rows: rows) == 2)
}

@Test func theLitAreaFitsInAThinPane() {
  let w = Workspace(folder: "/tmp"), pane = w.focusedPane.id
  for width in [0.0, 1, 3, 7, 9] {
    let stage = CGRect(x: 0, y: 0, width: width, height: 600)
    for drop in [Drop.edge(pane, .left), .edge(pane, .top), .join(pane, at: 0)] {
      let lit = Drops.highlight(for: drop, in: w, stage: stage, point: CGPoint(x: 0, y: 300))!
      #expect(lit.minX.isFinite && lit.width >= 0 && stage.contains(CGPoint(x: lit.minX, y: 300)) || width == 0)
      #expect(!lit.isNull)
    }
  }
}
