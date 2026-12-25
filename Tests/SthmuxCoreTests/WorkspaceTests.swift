import Foundation
import Testing
@testable import SthmuxCore

private let stage = CGRect(x: 0, y: 0, width: 1001, height: 600)

private struct Demo {
  var w = Workspace(folder: "/work/my-app")
  let a, e, b, c, d, r: ItemID
  let app, api, shop: SideID

  init() {
    a = w.focusedItem.id
    app = w.active
    e = w.addItem(.terminal(folder: "/work/my-app"), to: w.focusedPane.id)
    b = w.split(w.focusedPane.id, .right, .terminal(folder: "/work/my-app"))
    c = w.addSide(.terminal(folder: "/work/api"))
    api = w.active
    d = w.addSide(.terminal(folder: "/work/shop"))
    shop = w.active
    r = w.split(w.focusedPane.id, .right, .reader(path: "/work/shop/PLAN.md"))
    w.selectSide(at: 0)
    w.select(a)
  }

  func pane(_ item: ItemID) -> PaneID { w.location(of: item)!.pane }
  func shape(_ side: SideID) -> String {
    let names = [a: "a", e: "e", b: "b", c: "c", d: "d", r: "r"]
    func walk(_ t: Tree) -> String {
      switch t {
      case .pane(let p):
        let pane = w.panes[p]!
        return "[" + pane.items.map { ($0 == pane.selected ? "*" : "") + (names[$0] ?? "?") }.joined(separator: ",") + "]"
      case .split(_, let axis, _, let x, let y):
        return "\(axis.rawValue)(\(walk(x)) \(walk(y)))"
      }
    }
    return walk(w.sides.first { $0.id == side }!.tree)
  }
}

@Test func startsWithTheDemoShape() {
  let t = Demo()
  #expect(t.shape(t.app) == "row([*a,e] [*b])")
  #expect(t.shape(t.api) == "[*c]")
  #expect(t.shape(t.shop) == "row([*d] [*r])")
}

@Test func splitOutRight() {
  var t = Demo()
  t.w.move(.item(t.e), to: .edge(t.pane(t.a), .right))
  #expect(t.shape(t.app) == "row(row([*a] [*e]) [*b])")
  #expect(t.w.focusedItem.id == t.e)
}

@Test func joinByMiddle() {
  var t = Demo()
  t.w.move(.item(t.e), to: .join(t.pane(t.b), at: 1))
  #expect(t.shape(t.app) == "row([*a] [b,*e])")
  #expect(t.w.focusedItem.id == t.e)
}

@Test func joinByBarGoesFirstAndIsSelected() {
  var t = Demo()
  t.w.move(.item(t.e), to: .join(t.pane(t.b), at: 0))
  #expect(t.shape(t.app) == "row([*a] [*e,b])")
}

@Test func lastTabClosesItsPane() {
  var t = Demo()
  t.w.move(.item(t.b), to: .join(t.pane(t.a), at: 1))
  #expect(t.shape(t.app) == "[a,*b,e]")
  #expect(t.w.panes.count == 4)
}

@Test func reorderInTheBar() {
  var t = Demo()
  t.w.move(.item(t.a), to: .join(t.pane(t.a), at: 2))
  #expect(t.shape(t.app) == "row([e,*a] [*b])")
}

@Test func tabToTheSideList() {
  var t = Demo()
  t.w.move(.item(t.e), to: .sideList(at: 3))
  #expect(t.w.sides.count == 4)
  #expect(t.w.active == t.w.sides[3].id)
  #expect(t.shape(t.w.active) == "[*e]")
  #expect(t.shape(t.app) == "row([*a] [*b])")
  #expect(t.w.name(of: t.w.active) == "my-app")
}

@Test func barMovesTheWholePane() {
  var t = Demo()
  t.w.move(.pane(t.pane(t.a)), to: .edge(t.pane(t.b), .bottom))
  #expect(t.shape(t.app) == "column([*b] [*a,e])")
}

@Test func paneToTheSideListKeepsItsTabs() {
  var t = Demo()
  t.w.move(.pane(t.pane(t.a)), to: .sideList(at: 0))
  #expect(t.shape(t.w.sides[0].id) == "[*a,e]")
  #expect(t.shape(t.app) == "[*b]")
}

@Test func sideTabToTheMiddle() {
  var t = Demo()
  t.w.move(.side(t.api), to: .join(t.pane(t.a), at: 2))
  #expect(t.shape(t.app) == "row([a,e,*c] [*b])")
  #expect(t.w.sides.map(\.id) == [t.app, t.shop])
}

@Test func sideTabSplitKeepsItsLayout() {
  var t = Demo()
  t.w.move(.side(t.shop), to: .edge(t.pane(t.b), .right))
  #expect(t.shape(t.app) == "row([*a,e] row([*b] row([*d] [*r])))")
  #expect(t.w.sides.map(\.id) == [t.app, t.api])
}

@Test func sideTabsReorder() {
  var t = Demo()
  t.w.move(.side(t.app), to: .sideList(at: 2))
  #expect(t.w.sides.map(\.id) == [t.api, t.app, t.shop])
  t.w.move(.side(t.shop), to: .sideList(at: 0))
  #expect(t.w.sides.map(\.id) == [t.shop, t.api, t.app])
  #expect(t.w.active == t.app)
}

@Test func movesThatMakeNoSenseChangeNothing() {
  let t = Demo()
  var w = t.w
  w.move(.pane(t.pane(t.a)), to: .edge(t.pane(t.a), .left))
  w.move(.item(t.b), to: .edge(t.pane(t.b), .left))
  w.move(.side(t.app), to: .join(t.pane(t.a), at: 0))
  w.move(.side(t.app), to: .edge(t.pane(t.a), .left))
  w.move(.item(UUID()), to: .sideList(at: 0))
  w.move(.item(t.a), to: .join(UUID(), at: 0))
  #expect(w == t.w)
  w.selectSide(at: 1)
  let before = w
  w.move(.item(t.c), to: .sideList(at: 0))
  w.move(.pane(t.pane(t.c)), to: .sideList(at: 0))
  #expect(w == before)
}

@Test func closingATabPicksTheNextOne() {
  var t = Demo()
  t.w.close(t.a)
  #expect(t.shape(t.app) == "row([*e] [*b])")
  t.w.close(t.e)
  #expect(t.shape(t.app) == "[*b]")
  #expect(t.w.focusedItem.id == t.b)
  t.w.close(t.b)
  #expect(t.w.active == t.api)
  #expect(t.w.sides.count == 2)
}

@Test func closingAHiddenTabKeepsTheSelectedOne() {
  var t = Demo()
  t.w.close(t.e)
  #expect(t.shape(t.app) == "row([*a] [*b])")
}

@Test func closingEverythingLeavesOneTerminalAtHome() {
  var w = Workspace(folder: "/a")
  let old = w.focusedItem.id
  w.close(old)
  #expect(w.sides.count == 1)
  #expect(w.focusedItem.id != old)
  #expect(w.focusedItem.kind == .terminal(folder: NSHomeDirectory()))
  #expect(w.items.count == 1 && w.panes.count == 1)
}

@Test func aClosedTabComesBackWhereItWas() {
  var t = Demo()
  let closed = t.w.close(t.a)!
  t.w.reopen(closed)
  #expect(t.shape(t.app) == "row([*a,e] [*b])")
  let alone = t.w.close(t.b)!
  t.w.reopen(alone)
  #expect(t.w.focusedItem.id == t.b)
  #expect(t.w.items.count == 6)
}

@Test func aClosedSideTabComesBackWhole() {
  var t = Demo()
  let closed = t.w.closeSide(t.shop)!
  #expect(t.w.items.count == 4)
  t.w.reopen(closed)
  #expect(t.shape(t.shop) == "row([*d] [*r])")
  #expect(t.w.active == t.shop)
}

@Test func namesComeFromTheFirstTerminal() {
  var w = Workspace(folder: NSHomeDirectory())
  #expect(w.name(of: w.active) == (NSHomeDirectory() as NSString).lastPathComponent)
  w.setFolder("/work/api", of: w.focusedItem.id)
  #expect(w.name(of: w.active) == "api")
  w.rename(w.active, to: "Search")
  #expect(w.name(of: w.active) == "Search")
  w.rename(w.active, to: "  ")
  #expect(w.name(of: w.active) == "api")
  _ = w.addSide(.terminal(folder: "/"))
  #expect(w.name(of: w.active) == "/")
}

@Test func aPaneTabKeepsItsOwnName() throws {
  var w = Workspace(folder: "/work/api")
  let item = w.focusedItem.id
  w.rename(item: item, to: "  Server ")
  #expect(w.items[item]?.customName == "Server")
  w.setFolder("/work/shop", of: item)
  #expect(w.items[item]?.customName == "Server")
  #expect(w.name(of: w.active) == "shop")
  #expect(try JSONDecoder().decode(Workspace.self, from: JSONEncoder().encode(w)) == w)
  _ = w.addItem(.terminal(folder: "/"), to: w.focusedPane.id)
  let closed = w.close(item)
  w.reopen(try #require(closed))
  #expect(w.items.values.contains { $0.customName == "Server" })
  w.rename(item: item, to: " ")
  #expect(w.items[item]?.customName == nil)
}

@Test func keysWalkThroughTabsAndPanes() {
  var t = Demo()
  t.w.cycleItem(by: 1)
  #expect(t.w.focusedItem.id == t.e)
  t.w.cycleItem(by: 1)
  #expect(t.w.focusedItem.id == t.a)
  t.w.cycleItem(by: -1)
  #expect(t.w.focusedItem.id == t.e)
  t.w.selectItem(at: 0)
  #expect(t.w.focusedItem.id == t.a)
  t.w.selectItem(at: 7)
  #expect(t.w.focusedItem.id == t.a)
  t.w.selectItem(at: -1)
  #expect(t.w.focusedItem.id == t.e)
  t.w.cyclePane(by: 1)
  #expect(t.w.focusedItem.id == t.b)
  t.w.cyclePane(by: 1)
  #expect(t.w.focusedItem.id == t.e)
  t.w.selectSide(at: -1)
  #expect(t.w.active == t.shop)
  t.w.selectSide(at: 9)
  #expect(t.w.active == t.shop)
}

@Test func aNewTabOpensNextToTheCurrentOne() {
  var t = Demo()
  let n = t.w.addItem(.terminal(folder: "/x"), to: t.pane(t.a))
  #expect(t.w.panes[t.pane(t.a)]!.items == [t.a, n, t.e])
  #expect(t.w.focusedItem.id == n)
}

@Test func selectingATabElsewhereOpensItsSideTab() {
  var t = Demo()
  t.w.select(t.r)
  #expect(t.w.active == t.shop)
  #expect(t.w.focusedItem.id == t.r)
}

@Test func surviveSavingAndLoading() throws {
  let t = Demo()
  let data = try JSONEncoder().encode(t.w)
  #expect(try JSONDecoder().decode(Workspace.self, from: data) == t.w)
}

@Test func readersOpenBesideAndShareOnePane() {
  var w = Workspace(folder: "/a")
  let terminal = w.focusedItem.id
  let first = w.read("/a/x.md", from: terminal)
  #expect(w.focusedItem.id == terminal)
  #expect(w.dividers(in: stage).map(\.axis) == [.row])
  let second = w.read("/a/y.md", from: terminal)
  let pane = w.panes[w.location(of: first)!.pane]!
  #expect(pane.items == [first, second])
  #expect(pane.selected == second)
  #expect(w.read("/a/x.md", from: terminal) == first)
  #expect(w.panes[pane.id]!.selected == first)
  #expect(w.items.count == 3)
  #expect(w.focusedItem.id == terminal)
}

@Test func aReaderInAnotherSideTabIsNotUsed() {
  var w = Workspace(folder: "/a")
  let first = w.read("/a/x.md", from: w.focusedItem.id)
  w.addSide(.terminal(folder: "/b"))
  let again = w.read("/a/x.md", from: w.focusedItem.id)
  #expect(again != first)
  #expect(w.location(of: again)!.side == w.active)
}
