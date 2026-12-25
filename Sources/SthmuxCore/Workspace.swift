import CoreGraphics
import Foundation

public typealias ItemID = UUID
public typealias PaneID = UUID
public typealias SideID = UUID

public struct Item: Codable, Equatable, Sendable {
  public enum Kind: Codable, Equatable, Sendable { case terminal(folder: String), reader(path: String) }
  public let id: ItemID
  public var kind: Kind
  public var customName: String?

  public var isReader: Bool { if case .reader = kind { true } else { false } }
  public var folder: String {
    switch kind {
    case .terminal(let folder): folder
    case .reader(let path): (path as NSString).deletingLastPathComponent
    }
  }
}

public struct Pane: Codable, Equatable, Sendable {
  public let id: PaneID
  public var items: [ItemID]
  public var selected: ItemID
}

public struct SideTab: Codable, Equatable, Sendable {
  public let id: SideID
  public var customName: String?
  public var tree: Tree
  public var focus: PaneID
}

public struct Closed: Codable, Equatable, Sendable {
  public let items: [Item]
  var panes: [Pane]
  var side: SideTab
  var sideIndex: Int
  var spot: Int?
}

public struct Workspace: Codable, Equatable, Sendable {
  public private(set) var items: [ItemID: Item] = [:]
  public private(set) var panes: [PaneID: Pane] = [:]
  public private(set) var sides: [SideTab] = []
  public private(set) var active: SideID
  private var recent: [PaneID] = []

  public init(folder: String) {
    active = SideID()
    addSide(.terminal(folder: folder))
  }

  private var activeIndex: Int { sides.firstIndex { $0.id == active }! }
  public var activeSide: SideTab { sides[activeIndex] }
  public var focusedPane: Pane { panes[activeSide.focus]! }
  public var focusedItem: Item { items[focusedPane.selected]! }

  public func name(of side: SideID) -> String {
    guard let tab = sides.first(where: { $0.id == side }) else { return "" }
    if let name = tab.customName { return name }
    let inside = items(in: side).compactMap { items[$0] }
    guard let item = inside.first(where: { !$0.isReader }) ?? inside.first else { return "" }
    if case .reader(let path) = item.kind { return (path as NSString).lastPathComponent }
    return Workspace.shortName(item.folder)
  }

  public static func shortName(_ folder: String) -> String {
    (folder as NSString).lastPathComponent
  }

  public func items(in side: SideID) -> [ItemID] {
    sides.first { $0.id == side }?.tree.panes.flatMap { panes[$0]?.items ?? [] } ?? []
  }

  public func location(of item: ItemID) -> (side: SideID, pane: PaneID)? {
    guard let pane = panes.values.first(where: { $0.items.contains(item) }),
          let side = sides.first(where: { $0.tree.contains(pane.id) }) else { return nil }
    return (side.id, pane.id)
  }

  public func frames(in stage: CGRect) -> [PaneID: CGRect] { activeSide.tree.frames(in: stage) }

  public func size(of item: ItemID, in stage: CGRect) -> CGSize? {
    location(of: item).flatMap { place in sides.first { $0.id == place.side }?.tree.frames(in: stage)[place.pane]?.size }
  }

  public func dividers(in stage: CGRect) -> [Divider] {
    activeSide.tree.cuts(in: stage).map { Divider(split: $0.id, axis: $0.axis, frame: $0.frame) }
  }

  // Adding

  @discardableResult
  public mutating func addItem(_ kind: Item.Kind, to pane: PaneID) -> ItemID {
    let item = Item(id: ItemID(), kind: kind)
    guard let old = panes[pane] else { return focusedItem.id }
    items[item.id] = item
    let spot = old.items.firstIndex(of: old.selected).map { $0 + 1 } ?? old.items.count
    panes[pane]!.items.insert(item.id, at: spot)
    select(item.id)
    return item.id
  }

  @discardableResult
  public mutating func addSide(_ kind: Item.Kind) -> ItemID {
    let item = Item(id: ItemID(), kind: kind)
    items[item.id] = item
    addSide(holding: newPane([item.id], selected: item.id), at: sides.count)
    return item.id
  }

  @discardableResult
  public mutating func split(_ pane: PaneID, _ edge: Edge, _ kind: Item.Kind) -> ItemID {
    guard let side = sides.firstIndex(where: { $0.tree.contains(pane) }) else { return focusedItem.id }
    let item = Item(id: ItemID(), kind: kind)
    items[item.id] = item
    let fresh = newPane([item.id], selected: item.id)
    sides[side].tree = sides[side].tree.inserting(.pane(fresh), at: edge, of: pane)
    select(item.id)
    return item.id
  }

  private mutating func newPane(_ list: [ItemID], selected: ItemID) -> PaneID {
    let pane = Pane(id: PaneID(), items: list, selected: selected)
    panes[pane.id] = pane
    return pane.id
  }

  private mutating func addSide(holding pane: PaneID, at index: Int) {
    let side = SideTab(id: SideID(), customName: nil, tree: .pane(pane), focus: pane)
    sides.insert(side, at: min(max(index, 0), sides.count))
    active = side.id
    touch(pane)
  }

  @discardableResult
  public mutating func read(_ path: String, from item: ItemID) -> ItemID {
    guard let spot = location(of: item), let index = sides.firstIndex(where: { $0.id == spot.side }) else { return item }
    let focus = sides[index].focus, inside = items(in: spot.side)
    defer { sides[index].focus = focus }
    if let open = inside.first(where: { items[$0]?.kind == .reader(path: path) }), let pane = location(of: open)?.pane {
      panes[pane]!.selected = open
      return open
    }
    if let reader = inside.first(where: { items[$0]?.isReader == true }), let pane = location(of: reader)?.pane {
      return addItem(.reader(path: path), to: pane)
    }
    return split(spot.pane, .right, .reader(path: path))
  }

  // Closing

  @discardableResult
  public mutating func close(_ item: ItemID) -> Closed? {
    guard let place = location(of: item), let old = items[item],
          let index = sides.firstIndex(where: { $0.id == place.side }) else { return nil }
    let pane = panes[place.pane]!
    let closed = Closed(items: [old], panes: [pane], side: sides[index], sideIndex: index,
                        spot: pane.items.firstIndex(of: item))
    detach(item)
    items[item] = nil
    keepOneTerminal()
    return closed
  }

  @discardableResult
  public mutating func closeSide(_ side: SideID) -> Closed? {
    guard let index = sides.firstIndex(where: { $0.id == side }) else { return nil }
    let tab = sides[index], inside = items(in: side)
    let closed = Closed(items: inside.compactMap { items[$0] }, panes: tab.tree.panes.compactMap { panes[$0] },
                        side: tab, sideIndex: index, spot: nil)
    dropSide(at: index)
    for pane in tab.tree.panes { forget(pane) }
    inside.forEach { items[$0] = nil }
    keepOneTerminal()
    return closed
  }

  public mutating func reopen(_ closed: Closed) {
    closed.items.forEach { items[$0.id] = $0 }
    guard let spot = closed.spot, let item = closed.items.first else {
      closed.panes.forEach { panes[$0.id] = $0 }
      sides.insert(closed.side, at: min(closed.sideIndex, sides.count))
      active = closed.side.id
      touch(closed.side.focus)
      return
    }
    let pane = closed.panes[0]
    if panes[pane.id] != nil {
      panes[pane.id]!.items.insert(item.id, at: min(spot, panes[pane.id]!.items.count))
    } else if let side = sides.firstIndex(where: { $0.id == closed.side.id }) {
      let fresh = newPane([item.id], selected: item.id)
      sides[side].tree = sides[side].tree.inserting(.pane(fresh), at: .right, of: sides[side].focus)
    } else {
      addSide(holding: newPane([item.id], selected: item.id), at: closed.sideIndex)
      sides[activeIndex].customName = closed.side.customName
    }
    select(item.id)
  }

  private mutating func detach(_ item: ItemID) {
    guard let place = location(of: item) else { return }
    let list = panes[place.pane]!.items, spot = list.firstIndex(of: item)!
    panes[place.pane]!.items.remove(at: spot)
    guard list.count > 1 else { return detachPane(place.pane) }
    if panes[place.pane]!.selected == item {
      panes[place.pane]!.selected = panes[place.pane]!.items[min(spot, list.count - 2)]
    }
  }

  private mutating func detachPane(_ pane: PaneID, forgetting: Bool = true) {
    guard let index = sides.firstIndex(where: { $0.tree.contains(pane) }) else { return }
    if let rest = sides[index].tree.removing(pane) {
      sides[index].tree = rest
      if sides[index].focus == pane {
        sides[index].focus = recent.first { $0 != pane && rest.contains($0) } ?? rest.panes[0]
      }
    } else {
      dropSide(at: index)
    }
    if forgetting { forget(pane) }
  }

  private mutating func dropSide(at index: Int) {
    let gone = sides.remove(at: index)
    if active == gone.id, !sides.isEmpty { active = sides[min(index, sides.count - 1)].id }
  }

  private mutating func forget(_ pane: PaneID) {
    panes[pane] = nil
    recent.removeAll { $0 == pane }
  }

  private mutating func keepOneTerminal() {
    if sides.isEmpty { addSide(.terminal(folder: NSHomeDirectory())) }
  }

  // Selecting

  public mutating func select(_ item: ItemID) {
    guard let place = location(of: item) else { return }
    panes[place.pane]!.selected = item
    active = place.side
    focus(place.pane)
  }

  public mutating func selectSide(at index: Int) {
    let index = index == -1 ? sides.count - 1 : index
    guard sides.indices.contains(index) else { return }
    active = sides[index].id
    touch(sides[index].focus)
  }

  public mutating func selectItem(at index: Int) {
    let list = focusedPane.items, index = index == -1 ? list.count - 1 : index
    if list.indices.contains(index) { select(list[index]) }
  }

  public mutating func focus(_ pane: PaneID) {
    guard activeSide.tree.contains(pane) else { return }
    sides[activeIndex].focus = pane
    touch(pane)
  }

  private mutating func touch(_ pane: PaneID) {
    recent.removeAll { $0 == pane }
    recent.insert(pane, at: 0)
  }

  public mutating func cycleItem(by step: Int) {
    let list = focusedPane.items, spot = list.firstIndex(of: focusedPane.selected)!
    select(list[wrap(spot + step, list.count)])
  }

  public mutating func cyclePane(by step: Int) {
    let list = activeSide.tree.panes, spot = list.firstIndex(of: activeSide.focus)!
    focus(list[wrap(spot + step, list.count)])
  }

  private func wrap(_ value: Int, _ count: Int) -> Int { ((value % count) + count) % count }

  public mutating func focusNeighbor(_ edge: Edge) {
    let frames = activeSide.tree.frames(in: CGRect(x: 0, y: 0, width: 100_000, height: 100_000))
    guard let own = frames[activeSide.focus] else { return }
    let touching = activeSide.tree.panes.filter { id in
      guard let other = frames[id], id != activeSide.focus else { return false }
      let across = edge.axis == .row
        ? min(own.maxY, other.maxY) - max(own.minY, other.minY)
        : min(own.maxX, other.maxX) - max(own.minX, other.minX)
      let gap: CGFloat = switch edge {
      case .left: own.minX - other.maxX
      case .right: other.minX - own.maxX
      case .top: own.minY - other.maxY
      case .bottom: other.minY - own.maxY
      }
      return across > 0 && abs(gap - Tree.line) < 1
    }
    if let next = recent.first(where: touching.contains) ?? touching.first { focus(next) }
  }

  // Editing

  public mutating func setFolder(_ folder: String, of item: ItemID) {
    guard let old = items[item], !old.isReader else { return }
    items[item]!.kind = .terminal(folder: folder)
  }

  public mutating func rename(_ side: SideID, to name: String?) {
    guard let index = sides.firstIndex(where: { $0.id == side }) else { return }
    sides[index].customName = Workspace.clean(name)
  }

  public mutating func rename(item: ItemID, to name: String?) { items[item]?.customName = Workspace.clean(name) }

  private static func clean(_ name: String?) -> String? {
    name.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
  }

  // Sizes

  mutating func replaceFolders(_ change: (String) -> String) {
    for (id, item) in items {
      if case .terminal(let folder) = item.kind { items[id]!.kind = .terminal(folder: change(folder)) }
    }
  }

  var isSound: Bool {
    let placed = sides.flatMap(\.tree.panes), held = panes.values.flatMap(\.items)
    return sides.contains { $0.id == active } && sides.allSatisfy { $0.tree.contains($0.focus) }
      && placed.count == panes.count && Set(placed) == Set(panes.keys)
      && held.count == items.count && Set(held) == Set(items.keys)
      && panes.allSatisfy { $0.key == $0.value.id && $0.value.items.contains($0.value.selected) } && items.allSatisfy { $0.key == $0.value.id }
  }

  public mutating func equalize() { sides[activeIndex].tree = activeSide.tree.equalized() }

  public mutating func resize(_ edge: Edge, by points: CGFloat, in stage: CGRect) {
    guard let id = activeSide.tree.closestSplit(around: activeSide.focus, axis: edge.axis),
          let cut = activeSide.tree.cuts(in: stage).first(where: { $0.id == id }) else { return }
    set(cut, to: cut.first + (edge.isFirst ? -points : points))
  }

  public mutating func moveDivider(_ split: UUID, to point: CGPoint, in stage: CGRect) {
    guard let cut = activeSide.tree.cuts(in: stage).first(where: { $0.id == split }) else { return }
    set(cut, to: cut.axis == .row ? point.x - cut.area.minX : point.y - cut.area.minY)
  }

  private mutating func set(_ cut: Tree.Cut, to length: CGFloat) {
    sides[activeIndex].tree = activeSide.tree.settingRatio(cut.ratio(for: length), of: cut.id)
  }

  // Moving

  public mutating func move(_ cargo: Cargo, to drop: Drop) {
    guard allows(cargo, on: drop) else { return }
    switch drop {
    case .sideList(let index): moveToList(cargo, index)
    case .join(let pane, let index): join(cargo, pane, index)
    case .edge(let pane, let edge): attach(cargo, pane, edge)
    }
  }

  public func allows(_ cargo: Cargo, on drop: Drop) -> Bool {
    let from: SideTab?, own: [PaneID]
    switch cargo {
    case .item(let item):
      guard let place = location(of: item) else { return false }
      from = sides.first { $0.id == place.side }
      own = panes[place.pane]!.items.count == 1 ? [place.pane] : []
    case .pane(let pane):
      from = sides.first { $0.tree.contains(pane) }
      own = [pane]
    case .side(let side):
      from = sides.first { $0.id == side }
      own = from?.tree.panes ?? []
    }
    guard let from else { return false }
    switch drop {
    case .sideList:
      if case .side = cargo { return true }
      return from.tree.panes != own
    case .edge(let pane, _): return panes[pane] != nil && !own.contains(pane)
    case .join(let pane, _):
      if case .item = cargo { return panes[pane] != nil }
      return panes[pane] != nil && !own.contains(pane)
    }
  }

  private mutating func moveToList(_ cargo: Cargo, _ index: Int) {
    switch cargo {
    case .side(let side):
      let from = sides.firstIndex { $0.id == side }!
      let tab = sides.remove(at: from)
      sides.insert(tab, at: min(max(index > from ? index - 1 : index, 0), sides.count))
    case .item(let item):
      detach(item)
      addSide(holding: newPane([item], selected: item), at: index)
    case .pane(let pane):
      detachPane(pane, forgetting: false)
      addSide(holding: pane, at: index)
    }
  }

  private mutating func join(_ cargo: Cargo, _ pane: PaneID, _ index: Int) {
    var index = index
    let moving: [ItemID], shown: ItemID
    switch cargo {
    case .item(let item):
      (moving, shown) = ([item], item)
      if let spot = panes[pane]!.items.firstIndex(of: item) {
        panes[pane]!.items.remove(at: spot)
        if spot < index { index -= 1 }
      } else {
        detach(item)
      }
    case .pane(let from):
      (moving, shown) = (panes[from]!.items, panes[from]!.selected)
      detachPane(from)
    case .side(let side):
      let tab = sides.first { $0.id == side }!
      (moving, shown) = (items(in: side), panes[tab.focus]!.selected)
      dropSide(at: sides.firstIndex { $0.id == side }!)
      for old in tab.tree.panes { forget(old) }
    }
    panes[pane]!.items.insert(contentsOf: moving, at: min(max(index, 0), panes[pane]!.items.count))
    select(shown)
  }

  private mutating func attach(_ cargo: Cargo, _ pane: PaneID, _ edge: Edge) {
    let part: Tree, focus: PaneID
    switch cargo {
    case .item(let item):
      detach(item)
      focus = newPane([item], selected: item)
      part = .pane(focus)
    case .pane(let from):
      detachPane(from, forgetting: false)
      (part, focus) = (.pane(from), from)
    case .side(let side):
      let tab = sides.first { $0.id == side }!
      dropSide(at: sides.firstIndex { $0.id == side }!)
      (part, focus) = (tab.tree, tab.focus)
    }
    let index = sides.firstIndex { $0.tree.contains(pane) }!
    sides[index].tree = sides[index].tree.inserting(part, at: edge, of: pane)
    active = sides[index].id
    self.focus(focus)
  }
}
