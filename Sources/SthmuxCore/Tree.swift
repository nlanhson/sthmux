import CoreGraphics
import Foundation

public enum Edge: String, Codable, CaseIterable, Sendable {
  case left, right, top, bottom

  public var axis: Axis { self == .left || self == .right ? .row : .column }
  var isFirst: Bool { self == .left || self == .top }
}

public enum Axis: String, Codable, Sendable { case row, column }

public struct Divider: Equatable, Sendable {
  public let split: UUID
  public let axis: Axis
  public let frame: CGRect
}

public indirect enum Tree: Codable, Equatable, Sendable {
  case pane(PaneID)
  case split(id: UUID, Axis, ratio: Double, Tree, Tree)

  static let line: CGFloat = 1
  static let smallest: CGFloat = 100

  var panes: [PaneID] {
    switch self {
    case .pane(let id): [id]
    case .split(_, _, _, let a, let b): a.panes + b.panes
    }
  }

  func contains(_ pane: PaneID) -> Bool { panes.contains(pane) }

  func inserting(_ part: Tree, at edge: Edge, of target: PaneID) -> Tree {
    switch self {
    case .pane(let id):
      guard id == target else { return self }
      return edge.isFirst
        ? .split(id: UUID(), edge.axis, ratio: 0.5, part, self)
        : .split(id: UUID(), edge.axis, ratio: 0.5, self, part)
    case .split(let id, let axis, let ratio, let a, let b):
      return .split(id: id, axis, ratio: ratio,
                    a.inserting(part, at: edge, of: target), b.inserting(part, at: edge, of: target))
    }
  }

  func removing(_ pane: PaneID) -> Tree? {
    switch self {
    case .pane(let id): return id == pane ? nil : self
    case .split(let id, let axis, let ratio, let a, let b):
      guard let a = a.removing(pane) else { return b }
      guard let b = b.removing(pane) else { return a }
      return .split(id: id, axis, ratio: ratio, a, b)
    }
  }

  func settingRatio(_ value: Double, of target: UUID) -> Tree {
    guard case .split(let id, let axis, let ratio, let a, let b) = self else { return self }
    return .split(id: id, axis, ratio: id == target ? value : ratio,
                  a.settingRatio(value, of: target), b.settingRatio(value, of: target))
  }

  func equalized() -> Tree {
    guard case .split(let id, let axis, _, let a, let b) = self else { return self }
    let first = a.count(along: axis), second = b.count(along: axis)
    return .split(id: id, axis, ratio: Double(first) / Double(first + second), a.equalized(), b.equalized())
  }

  private func count(along axis: Axis) -> Int {
    guard case .split(_, let own, _, let a, let b) = self, own == axis else { return 1 }
    return a.count(along: axis) + b.count(along: axis)
  }

  private func least(along axis: Axis) -> CGFloat {
    guard case .split(_, let own, _, let a, let b) = self else { return Tree.smallest }
    let first = a.least(along: axis), second = b.least(along: axis)
    return own == axis ? first + second + Tree.line : max(first, second)
  }

  struct Cut {
    let id: UUID
    let axis: Axis
    let area: CGRect
    let first: CGFloat
    let range: ClosedRange<CGFloat>

    var frame: CGRect {
      axis == .row
        ? CGRect(x: area.minX + first, y: area.minY, width: Tree.line, height: area.height)
        : CGRect(x: area.minX, y: area.minY + first, width: area.width, height: Tree.line)
    }

    func ratio(for length: CGFloat) -> Double {
      let whole = (axis == .row ? area.width : area.height) - Tree.line
      guard whole > 0 else { return 0.5 }
      return min(max(length, range.lowerBound), range.upperBound) / whole
    }
  }

  func layout(in area: CGRect, pane: (PaneID, CGRect) -> Void, cut: (Cut) -> Void) {
    switch self {
    case .pane(let id): pane(id, area)
    case .split(let id, let axis, let ratio, let a, let b):
      let whole = max(0, (axis == .row ? area.width : area.height) - Tree.line)
      let low = a.least(along: axis), other = b.least(along: axis)
      let share = (whole * low / (low + other)).rounded(), high = whole - other
      let range = low <= high ? low...high : share...share
      let first = min(max((whole * ratio).rounded(), range.lowerBound), range.upperBound)
      cut(Cut(id: id, axis: axis, area: area, first: first, range: range))
      let rest = first + Tree.line
      let one: CGRect, two: CGRect
      if axis == .row {
        one = CGRect(x: area.minX, y: area.minY, width: first, height: area.height)
        two = CGRect(x: area.minX + rest, y: area.minY, width: max(0, area.width - rest), height: area.height)
      } else {
        one = CGRect(x: area.minX, y: area.minY, width: area.width, height: first)
        two = CGRect(x: area.minX, y: area.minY + rest, width: area.width, height: max(0, area.height - rest))
      }
      a.layout(in: one, pane: pane, cut: cut)
      b.layout(in: two, pane: pane, cut: cut)
    }
  }

  func frames(in stage: CGRect) -> [PaneID: CGRect] {
    var out: [PaneID: CGRect] = [:]
    layout(in: stage, pane: { out[$0] = $1 }, cut: { _ in })
    return out
  }

  func cuts(in stage: CGRect) -> [Cut] {
    var out: [Cut] = []
    layout(in: stage, pane: { _, _ in }, cut: { out.append($0) })
    return out
  }

  func closestSplit(around pane: PaneID, axis: Axis) -> UUID? {
    guard case .split(let id, let own, _, let a, let b) = self else { return nil }
    let inside = a.contains(pane) ? a : b
    return inside.closestSplit(around: pane, axis: axis) ?? (own == axis ? id : nil)
  }
}
