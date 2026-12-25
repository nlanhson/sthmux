import AppKit
@testable import SthmuxCore
import Testing
@testable import SthmuxApp

private final class FakeNotifier: Notifier {
  var asked = 0
  var sent: [Banner] = []
  var shown: [ItemID: Banner] = [:]
  func prepare() { asked += 1 }
  func send(_ banner: Banner) {
    sent.append(banner)
    shown[banner.item] = banner
  }
  func withdraw(_ items: Set<ItemID>) { items.forEach { shown[$0] = nil } }
}

extension WindowTests {
@MainActor
@Suite(.serialized)
final class NotifyTests {
  private let s: Session
  private let hidden, beside, focused: ItemID
  private let fake = FakeNotifier()
  private var isFront = true
  private let folder = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)")

  init() {
    Bench.started
    let store = StateStore(folder: folder)
    try? store.save(SavedState(workspace: Workspace(folder: "/private/tmp"), window: CGRect(x: 0, y: 0, width: 1000, height: 600), sideOpen: true, chats: [:]))
    s = Session(store: store, resources: nil)
    Bench.current = s.controller
    s.controller.window?.layoutIfNeeded()
    s.controller.render()
    hidden = s.controller.workspace.focusedItem.id
    s.controller.run(.newItem)
    beside = s.controller.workspace.focusedItem.id
    s.controller.run(.split(.right))
    focused = s.controller.workspace.focusedItem.id
    #expect(s.notifier == nil)
    s.notifier = fake
    s.isFront = { [weak self] in self?.isFront == true }
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  private func hook(_ event: String, tool: String? = nil, agent: String? = nil) -> ClaudeEvent {
    .hook(HookPayload(event: event, sessionID: "one", agentID: agent, toolName: tool, filePath: nil, source: nil, input: nil, backgroundTypes: []))
  }

  private func start(_ item: ItemID) {
    s.receive(item, .started(Launch(arguments: [], folder: "/private/tmp", configDir: nil)))
    s.receive(item, hook("SessionStart"))
  }

  private func finish(_ item: ItemID) {
    start(item)
    s.receive(item, hook("UserPromptSubmit"))
    s.receive(item, hook("Stop"))
  }

  private func ask(_ item: ItemID) {
    start(item)
    s.receive(item, hook("UserPromptSubmit"))
    s.receive(item, hook("PermissionRequest", tool: "Write"))
  }

  @Test func aTabBehindAnotherOneCallsYou() {
    finish(hidden)
    #expect(fake.sent == [Banner(item: hidden, title: "tmp", subtitle: "", body: "Claude is done")])
  }

  @Test func aTabInAnotherSideTabCallsYou() {
    s.controller.run(.newSide)
    ask(focused)
    #expect(fake.sent.map(\.item) == [focused])
    #expect(fake.sent.first?.body == "Claude has a question")
  }

  @Test func thePaneNextToYouCallsYouUntilYouGoThere() {
    finish(beside)
    #expect(s.controller.dots(beside) == .done)
    #expect(fake.sent.map(\.item) == [beside])
    #expect(fake.shown[beside] != nil)
    s.controller.change { $0.select(beside) }
    #expect(fake.shown.isEmpty)
  }

  @Test func thePaneYouAreInStaysQuiet() {
    finish(focused)
    ask(focused)
    #expect(fake.sent.isEmpty)
  }

  @Test func everyTabCallsYouWhenYouAreInAnotherApp() {
    isFront = false
    finish(focused)
    finish(beside)
    ask(hidden)
    #expect(fake.sent.map(\.item) == [focused, beside, hidden])
  }

  @Test func aPaneHiddenByTheBigOneCallsYouUntilYouGoThere() {
    s.controller.run(.zoom)
    finish(beside)
    s.controller.run(.zoom)
    #expect(fake.shown[beside] != nil)
    s.controller.change { $0.select(beside) }
    #expect(fake.shown.isEmpty)
  }

  @Test func theNamesAreTheOnesInTheWindow() {
    s.controller.change { $0.rename($0.active, to: "Shop") }
    start(hidden)
    (s.controller.views[hidden] as! TerminalView).title = "Fix login"
    s.receive(hidden, hook("UserPromptSubmit"))
    s.receive(hidden, hook("Stop"))
    #expect(fake.sent == [Banner(item: hidden, title: "Shop", subtitle: "Fix login", body: "Claude is done")])
  }

  @Test func oneFinishCallsYouOnce() {
    finish(hidden)
    s.receive(hidden, hook("SubagentStop", agent: "a"))
    s.receive(hidden, hook("Stop"))
    #expect(fake.sent.count == 1)
  }

  @Test func twoQuestionsAtOnceCallYouOnce() {
    ask(hidden)
    s.receive(hidden, hook("PermissionRequest", tool: "Bash"))
    #expect(fake.sent.count == 1)
    s.receive(hidden, hook("PostToolUse", tool: "Write"))
    #expect(fake.shown[hidden]?.body == "Claude has a question")
  }

  @Test func aFinishAfterAQuestionCallsYouAgain() {
    ask(hidden)
    s.receive(hidden, hook("PostToolUse", tool: "Write"))
    #expect(fake.shown.isEmpty)
    s.receive(hidden, hook("Stop"))
    #expect(fake.sent.map(\.body) == ["Claude has a question", "Claude is done"])
  }

  @Test func lookingAtTheTabTakesTheBannerBack() {
    finish(hidden)
    s.controller.change { $0.select(hidden) }
    #expect(fake.shown.isEmpty)
  }

  @Test func comingBackTakesBackOnlyTheOneYouAreIn() {
    isFront = false
    [hidden, beside, focused].forEach(finish)
    #expect(fake.shown.count == 3)
    isFront = true
    s.cameToFront()
    #expect(Set(fake.shown.keys) == [hidden, beside])
    #expect(s.controller.dots(beside) == .done)
  }

  @Test func itIsTakenBackWhenClaudeGoesOnOrEnds() {
    finish(hidden)
    s.receive(hidden, hook("UserPromptSubmit"))
    #expect(fake.shown.isEmpty)
    s.receive(hidden, hook("Stop"))
    #expect(fake.shown.count == 1)
    s.receive(hidden, .exited)
    #expect(fake.shown.isEmpty)
  }

  @Test func closingTheTabTakesTheBannerBack() {
    finish(hidden)
    s.controller.close(hidden, asking: false)
    #expect(fake.shown.isEmpty)
  }

  @Test func quittingTakesEverythingBack() {
    isFront = false
    [hidden, beside].forEach(finish)
    s.leave()
    #expect(fake.shown.isEmpty)
    s.receive(focused, hook("Stop"))
    #expect(fake.sent.count == 2)
  }

  @Test func permissionIsAskedWhenTheFirstClaudeStarts() {
    #expect(fake.asked == 0)
    start(hidden)
    #expect(fake.asked == 1)
    #expect(fake.sent.isEmpty)
  }

  @Test func reopeningAndReadersNeverCallYou() throws {
    isFront = false
    let file = folder.appending(path: "a.md")
    try Data("# A".utf8).write(to: file)
    s.controller.change { $0.read(file.path, from: hidden) }
    let reader = try #require(s.controller.workspace.items.values.first(where: \.isReader)?.id)
    s.controller.onRead(reader)
    #expect(s.controller.dots(reader) == .done)
    start(hidden)
    #expect(fake.sent.isEmpty)
  }

  @Test func clickingItGoesThere() {
    s.controller.run(.newSide)
    ask(hidden)
    s.open(hidden)
    #expect(s.controller.workspace.focusedItem.id == hidden)
    #expect(s.controller.dots(hidden) == .idle)
    #expect(fake.shown.isEmpty)
    s.open(ItemID())
    #expect(s.controller.workspace.focusedItem.id == hidden)
  }

  @Test func theKeyGoesToTheOneWaitingLongest() {
    s.controller.run(.newSide)
    let last = s.controller.workspace.focusedItem.id
    finish(beside)
    ask(hidden)
    finish(focused)
    s.receive(beside, hook("PermissionRequest", tool: "Bash", agent: "a"))
    var visited: [ItemID] = []
    for _ in 0..<4 {
      s.controller.run(.nextWaiting)
      visited.append(s.controller.workspace.focusedItem.id)
    }
    #expect(visited == [beside, hidden, focused, focused])
    #expect(!visited.contains(last))
  }

  @Test func theKeySkipsOnesThatWentOnOrClosed() {
    s.controller.run(.newSide)
    finish(hidden)
    finish(beside)
    finish(focused)
    s.receive(hidden, hook("UserPromptSubmit"))
    s.controller.close(beside, asking: false)
    s.controller.run(.nextWaiting)
    #expect(s.controller.workspace.focusedItem.id == focused)
  }
}
}
