import CoreGraphics
import Foundation
import Testing
@testable import SthmuxCore

struct Dice: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}

private struct Player {
  var dice: Dice
  var w = Workspace(folder: "/tmp")
  var closed: [Closed] = []
  var gone: [UUID] = [UUID()]

  mutating func roll(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &dice) }
  mutating func item() -> ItemID { roll(0...9) == 0 ? gone.randomElement(using: &dice)! : w.items.keys.sorted { $0.uuidString < $1.uuidString }.randomElement(using: &dice)! }
  mutating func pane() -> PaneID { roll(0...9) == 0 ? gone.randomElement(using: &dice)! : w.panes.keys.sorted { $0.uuidString < $1.uuidString }.randomElement(using: &dice)! }
  mutating func side() -> SideID { roll(0...9) == 0 ? gone.randomElement(using: &dice)! : w.sides.randomElement(using: &dice)!.id }
  mutating func edge() -> Edge { Edge.allCases.randomElement(using: &dice)! }
  mutating func kind() -> Item.Kind { roll(0...3) == 0 ? .reader(path: "/tmp/\(roll(0...3)).md") : .terminal(folder: "/tmp") }
  mutating func stage() -> CGRect { CGRect(x: 0, y: 0, width: roll(0...1) == 0 ? roll(0...3) : roll(4...2_000), height: roll(0...1) == 0 ? roll(0...3) : roll(4...1_200)) }

  mutating func cargo() -> Cargo {
    switch roll(0...2) {
    case 0: .item(item())
    case 1: .pane(pane())
    default: .side(side())
    }
  }

  mutating func drop() -> Drop {
    switch roll(0...2) {
    case 0: .sideList(at: roll(-2...9))
    case 1: .join(pane(), at: roll(-2...9))
    default: .edge(pane(), edge())
    }
  }

  mutating func step() -> String {
    let many = w.items.count > 30
    switch roll(0...19) {
    case 0 where !many: let (k, p) = (kind(), pane()); w.addItem(k, to: p); return "addItem"
    case 1 where !many: w.addSide(kind()); return "addSide"
    case 2 where !many, 3 where !many: let (p, e, k) = (pane(), edge(), kind()); w.split(p, e, k); return "split"
    case 4 where !many: let i = item(); w.read("/tmp/\(roll(0...3)).md", from: i); return "read"
    case 5, 6, 7:
      let i = item()
      if let c = w.close(i) { closed.append(c); gone.append(i) }
      return "close"
    case 8:
      let s = side()
      if let c = w.closeSide(s) { closed.append(c); gone.append(s) }
      return "closeSide"
    case 9 where !many: if let c = closed.popLast() { w.reopen(c) }; return "reopen"
    case 10: w.select(item()); return "select"
    case 11: w.selectSide(at: roll(-3...9)); w.selectItem(at: roll(-3...9)); return "selectAt"
    case 12: w.focus(pane()); w.focusNeighbor(edge()); return "focus"
    case 13: w.cycleItem(by: roll(-3...3)); w.cyclePane(by: roll(-3...3)); return "cycle"
    case 14: w.equalize(); return "equalize"
    case 15: let (e, n, s) = (edge(), roll(-3_000...3_000), stage()); w.resize(e, by: CGFloat(n), in: s); return "resize"
    case 16:
      let s = stage()
      if let d = w.dividers(in: s).randomElement(using: &dice) { w.moveDivider(d.split, to: CGPoint(x: roll(-900...3_000), y: roll(-900...3_000)), in: s) }
      return "divider"
    case 17: let (s, n) = (side(), roll(0...2)); w.rename(s, to: ["", "name", nil][n]); w.rename(item: item(), to: ["", "name", nil][n]); return "rename"
    default:
      let (c, d) = (cargo(), drop())
      let allowed = w.allows(c, on: d), before = w
      w.move(c, to: d)
      return allowed || w == before ? "move \(c) \(d)" : "REFUSED MOVE CHANGED SOMETHING"
    }
  }

  mutating func fault() -> String? {
    guard w.isSound else { return "not sound" }
    guard Set(w.sides.map(\.id)).count == w.sides.count else { return "side twice" }
    guard w.items[w.focusedItem.id] != nil, w.panes[w.focusedPane.id] != nil else { return "focus lost" }
    let area = stage(), frames = w.frames(in: area).map(\.value)
    guard frames.count == w.activeSide.tree.panes.count else { return "frames missing" }
    for (index, frame) in frames.enumerated() {
      guard frame.width >= 0, frame.height >= 0, frame.width.isFinite, frame.height.isFinite else { return "bad frame \(frame)" }
      if area.width > 700, area.height > 700, frame.width < 5 || frame.height < 5 { return "invisible \(frame) in \(area)" }
      if area.width > 700, area.height > 700, !area.insetBy(dx: -0.01, dy: -0.01).contains(frame) { return "outside \(frame) of \(area)" }
      for other in frames[(index + 1)...] where frame.intersection(other).width > 0.01 && frame.intersection(other).height > 0.01 { return "overlap" }
    }
    for item in w.items.keys where w.size(of: item, in: area) == nil { return "no size" }
    return nil
  }
}

@Test(arguments: 0..<(Int(ProcessInfo.processInfo.environment["STHMUX_GAMES"] ?? "") ?? 40))
func randomMovesNeverBreakTheLayout(seed: Int) throws {
  var player = Player(dice: Dice(state: UInt64(seed)))
  for turn in 0..<400 {
    let before = player.w.items.count, step = player.step()
    if let fault = player.fault() {
      Issue.record("seed \(seed) turn \(turn) \(step): \(fault), \(before) tabs before")
      return
    }
    #expect(!step.hasPrefix("REFUSED"), "seed \(seed) turn \(turn)")
    if step.hasPrefix("move") { #expect(player.w.items.count == before, "seed \(seed) turn \(turn) \(step)") }
  }
  let data = try JSONEncoder().encode(player.w)
  #expect(try JSONDecoder().decode(Workspace.self, from: data) == player.w)
}

private func damaged(_ value: Any, _ dice: inout Dice) -> Any {
  let odd: [Any] = [0, -1, 1e308, -1e308, 1e-320, "", "x", "/", "\u{0}", "../..", String(repeating: "a", count: 5_000), [Any](), [String: Any](), NSNull(), true, UUID().uuidString, 9_007_199_254_740_993 as Int64]
  if Int.random(in: 0..<60, using: &dice) == 0 { return odd.randomElement(using: &dice)! }
  if let map = value as? [String: Any] {
    var out: [String: Any] = [:]
    for (key, inner) in map where Int.random(in: 0..<200, using: &dice) != 0 { out[key] = damaged(inner, &dice) }
    return out
  }
  if let list = value as? [Any] {
    var out = list.map { damaged($0, &dice) }
    if !out.isEmpty, Int.random(in: 0..<60, using: &dice) == 0 { out.append(out.randomElement(using: &dice)!) }
    if !out.isEmpty, Int.random(in: 0..<60, using: &dice) == 0 { out.removeLast() }
    return out
  }
  return value
}

@Test(arguments: 0..<(Int(ProcessInfo.processInfo.environment["STHMUX_GAMES"] ?? "") ?? 20))
func damagedStateNeverBreaksTheStart(seed: Int) throws {
  var player = Player(dice: Dice(state: UInt64(seed) &+ 77_000))
  for _ in 0..<40 { _ = player.step() }
  let folder = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: folder) }
  let store = StateStore(folder: folder), id = player.w.focusedItem.id
  try store.save(SavedState(workspace: player.w, window: CGRect(x: 1, y: 2, width: 900, height: 700), sideOpen: true,
                            chats: [id: .init(sessionID: "a", launch: Launch(arguments: ["-c"], folder: "/tmp", configDir: nil))], textSizes: [id: 14], sideWidth: 240))
  let file = folder.appending(path: "state.json"), good = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
  for turn in 0..<25 {
    let bad = damaged(good, &player.dice)
    guard JSONSerialization.isValidJSONObject(bad) else { continue }
    var data = try JSONSerialization.data(withJSONObject: bad)
    if turn % 5 == 0 { data = data.prefix(Int.random(in: 0...data.count, using: &player.dice)) }
    try data.write(to: file)
    guard let state = store.load() else { continue }
    player.w = state.workspace
    if let fault = player.fault() { Issue.record("seed \(seed) turn \(turn): \(fault)"); return }
    for _ in 0..<20 {
      let step = player.step()
      if let fault = player.fault() { Issue.record("seed \(seed) turn \(turn) after \(step): \(fault)"); return }
    }
    player.closed = []
  }
}
