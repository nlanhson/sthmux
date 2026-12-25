import CoreGraphics
import Foundation

public enum Cargo: Equatable, Sendable { case item(ItemID), pane(PaneID), side(SideID) }

public enum Drop: Equatable, Sendable { case edge(PaneID, Edge), join(PaneID, at: Int), sideList(at: Int) }

public enum Drops {
  public static let bar: CGFloat = 28

  public static func drop(for cargo: Cargo, at point: CGPoint, in workspace: Workspace,
                          stage: CGRect, tabFrames: [PaneID: [CGRect]]) -> Drop? {
    if cargo == .side(workspace.active) { return nil }
    guard let (id, frame) = workspace.frames(in: stage).first(where: { $0.value.contains(point) }),
          let pane = workspace.panes[id] else { return nil }
    let own: Bool, alone: Bool
    switch cargo {
    case .item(let item): (own, alone) = (pane.items.contains(item), pane.items == [item])
    case .pane(let dragged): (own, alone) = (dragged == id, dragged == id)
    case .side: (own, alone) = (false, false)
    }
    let x = point.x - frame.minX, y = point.y - frame.minY
    if y < bar {
      if case .pane = cargo, own { return nil }
      let tabs = tabFrames[id] ?? []
      return .join(id, at: tabs.firstIndex { point.x < $0.midX } ?? pane.items.count)
    }
    if alone { return nil }
    let wide = max(80, frame.width / 4), tall = max(80, frame.height / 4)
    if x < wide { return .edge(id, .left) }
    if x > frame.width - wide { return .edge(id, .right) }
    if y < tall { return .edge(id, .top) }
    if y > frame.height - tall { return .edge(id, .bottom) }
    return own ? nil : .join(id, at: pane.items.count)
  }

  public static func highlight(for drop: Drop, in workspace: Workspace, stage: CGRect, point: CGPoint) -> CGRect? {
    let frames = workspace.frames(in: stage)
    switch drop {
    case .sideList: return nil
    case .join(let id, _):
      guard let frame = frames[id], point.y - frame.minY >= bar else { return nil }
      return inset(frame)
    case .edge(let id, let edge):
      return frames[id].map { inset(half(of: $0, edge)) }
    }
  }

  private static func inset(_ frame: CGRect) -> CGRect { frame.insetBy(dx: min(4, frame.width / 2), dy: min(4, frame.height / 2)) }

  public static func half(of frame: CGRect, _ edge: Edge) -> CGRect {
    let (a, b) = frame.divided(atDistance: edge.axis == .row ? frame.width / 2 : frame.height / 2,
                               from: edge.axis == .row ? .minXEdge : .minYEdge)
    return edge.isFirst ? a : b
  }

  public static func listIndex(at y: CGFloat, rows: [CGRect]) -> Int {
    rows.firstIndex { y < $0.midY } ?? rows.count
  }
}
