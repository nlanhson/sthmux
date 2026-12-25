import AppKit
@testable import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
@MainActor
@Suite(.serialized)
struct SessionTests {
  let s: Session
  let first, second: ItemID
  let front = Front()

  final class Front {
    var value = true
    let folder = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)")
    deinit { try? FileManager.default.removeItem(at: folder) }
  }

  var folder: URL { front.folder }

  init() {
    Bench.started
    let store = StateStore(folder: front.folder)
    try? store.save(SavedState(workspace: Workspace(folder: "/private/tmp"), window: CGRect(x: 0, y: 0, width: 1000, height: 600), sideOpen: true, chats: [:]))
    let session = Session(store: store, resources: nil)
    Bench.current = session.controller
    session.controller.window?.layoutIfNeeded()
    session.controller.render()
    first = session.controller.workspace.focusedItem.id
    session.controller.run(.split(.right))
    second = session.controller.workspace.focusedItem.id
    session.isFront = { [front] in front.value }
    s = session
  }

  private func hook(_ event: String, tool: String? = nil, file: String? = nil) -> ClaudeEvent {
    .hook(HookPayload(event: event, sessionID: "one", agentID: nil, toolName: tool, filePath: file, source: nil, input: nil, backgroundTypes: []))
  }

  private func turn(_ item: ItemID) {
    s.receive(item, .started(Launch(arguments: [], folder: "/tmp", configDir: nil)))
    s.receive(item, hook("SessionStart"))
    s.receive(item, hook("UserPromptSubmit"))
  }

  @Test func aPaneYouAreNotInGetsTheOutline() {
    turn(first)
    #expect(s.controller.dots(first) == .working)
    s.receive(first, hook("Stop"))
    #expect(s.controller.dots(first) == .done)
    let pane = s.controller.workspace.location(of: first)!.pane
    #expect(s.controller.stage.panes[pane]?.hasOutline == true)
    s.controller.run(.focus(.left))
    #expect(s.controller.dots(first) == .idle)
    #expect(s.controller.stage.panes[pane]?.hasOutline == false)
  }

  @Test func thePaneYouAreInGoesStraightToQuiet() {
    turn(second)
    s.receive(second, hook("Stop"))
    #expect(s.controller.dots(second) == .idle)
  }

  @Test func comingBackToTheAppCountsAsLooking() {
    turn(second)
    front.value = false
    s.receive(second, hook("Stop"))
    #expect(s.controller.dots(second) == .done)
    front.value = true
    s.cameToFront()
    #expect(s.controller.dots(second) == .idle)
  }

  @Test func gettingTheKeyboardBackCountsAsLooking() {
    turn(second)
    front.value = false
    s.receive(second, hook("Stop"))
    #expect(s.controller.dots(second) == .done)
    front.value = true
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: s.controller.window)
    #expect(s.controller.dots(second) == .idle)
  }

  @Test func theSocketLivesWithTheStateAndIsCleanedUp() throws {
    let old = folder.appending(path: "99999999-1.sock"), other = folder.appending(path: "\(getpid())-x.sock")
    for file in [old, other] { try Data().write(to: file) }
    let link = ClaudeLink(bin: folder, shell: folder, folder: folder) { _, _ in }
    let path = link.environment(for: first, replay: nil)["STHMUX_SOCKET"]!
    #expect(path.hasPrefix(folder.path) || path.hasPrefix(NSTemporaryDirectory()))
    #expect(FileManager.default.fileExists(atPath: path))
    #expect(!FileManager.default.fileExists(atPath: old.path))
    #expect(FileManager.default.fileExists(atPath: other.path))
    link.close()
    #expect(!FileManager.default.fileExists(atPath: path))
  }

  @Test func zoomSurvivesBeingShown() async {
    (s.controller.views[second] as! TerminalView).perform("increase_font_size:3")
    await Bench.settle(0.1)
    let normal = Engine.shared.config.textSize, next = reopened(), window = next.controller.window!
    window.alphaValue = 0
    window.orderBack(nil)
    await Bench.settle(0.5)
    #expect((next.controller.views[second] as! TerminalView).textSize == normal + 3)
    next.controller.run(.newItem)
    await Bench.settle(0.5)
    #expect((next.controller.views[next.controller.workspace.focusedItem.id] as! TerminalView).textSize == normal + 3)
    next.controller.run(.reloadConfig)
    await Bench.settle(0.3)
    #expect((next.controller.views[second] as! TerminalView).textSize == normal + 3)
    window.orderOut(nil)
    window.alphaValue = 1
  }

  @Test func theNameIsClaudesTitleOnlyWhileClaudeRuns() {
    let view = s.controller.views[first] as! TerminalView
    view.title = "claude --model opus"
    #expect(s.controller.title(of: first) == "tmp")
    turn(first)
    #expect(s.controller.title(of: first) == "tmp")
    view.title = "Add dark mode"
    #expect(s.controller.title(of: first) == "Add dark mode")
    s.receive(first, .exited)
    #expect(s.controller.title(of: first) == "tmp")
    #expect(s.controller.dots(first) == .none)
  }

  @Test func aChatIsKeptWhileClaudeIsStillStarting() {
    s.receive(first, .started(Launch(arguments: ["--resume", "one"], folder: "/tmp", configDir: nil)))
    s.leave()
    #expect(StateStore(folder: folder).load()?.chats[first]?.sessionID == "one")
  }

  @Test func zoomIsRemembered() async {
    let size = { (session: Session, item: ItemID) in (session.controller.views[item] as! TerminalView).textSize }
    let normal = Engine.shared.config.textSize
    #expect(size(s, first) == normal)
    (s.controller.views[second] as! TerminalView).perform("increase_font_size:3")
    await Bench.settle(0.2)
    #expect(size(s, second) == normal + 3)
    #expect(size(s, first) == normal)
    s.controller.run(.newItem)
    let third = focused
    #expect(size(s, third) == normal + 3)
    let next = reopened()
    #expect([first, second, third].map { size(next, $0) } == [normal, normal + 3, normal + 3])
    look(at: first)
    next.controller.change { $0.select(first) }
    next.controller.run(.newItem)
    #expect(size(next, next.controller.workspace.focusedItem.id) == normal)
    (next.controller.views[second] as! TerminalView).perform("reset_font_size")
    await Bench.settle(0.2)
    #expect(size(next, second) == normal)
  }

  @Test func sthmuxHasItsOwnTextSize() throws {
    let extra = project.appending(path: "Resources/sthmux.conf")
    #expect(Config(extra: extra.path).textSize == 14)
    #expect(Config(extra: nil).textSize != 14)
  }

  @Test func aCommandThatEndsTakesItsClaudeWithIt() async {
    let view = s.controller.views[first] as! TerminalView
    for _ in 0..<100 where !view.readAllText().contains("❯") { await Bench.settle(0.1) }
    turn(first)
    view.perform("text:sh -c 'kill -TSTP $$'\\r")
    for _ in 0..<40 where !view.readAllText().contains("suspended") { await Bench.settle(0.1) }
    await Bench.settle(0.3)
    #expect(s.controller.dots(first) == .working)
    view.perform("text:true\\r")
    await Bench.settle(0.5)
    #expect(s.controller.dots(first) == .working)
    s.receive(first, .exited)
    turn(first)
    view.perform("text:sleep 0.1\\r")
    for _ in 0..<40 where s.controller.dots(first) != .none { await Bench.settle(0.1) }
    #expect(s.controller.dots(first) == .none)
  }

  @Test func aSuspendedClaudeIsRememberedWhileAnotherRuns() async {
    let view = await prompt(first)
    turn(first)
    view.perform("text:sh -c 'kill -TSTP $$'\\r")
    for _ in 0..<40 where !view.readAllText().contains("suspended") { await Bench.settle(0.1) }
    await Bench.settle(0.3)
    let other = ClaudeEvent.hook(HookPayload(event: "SessionStart", sessionID: "two", agentID: nil, toolName: nil, filePath: nil, source: nil, input: nil, backgroundTypes: []))
    s.receive(first, .started(Launch(arguments: [], folder: "/tmp", configDir: nil)))
    s.receive(first, other)
    s.receive(first, .exited)
    #expect(s.controller.dots(first) == .working)
    view.perform("text:true\\r")
    await Bench.settle(0.4)
    s.receive(first, hook("Stop"))
    #expect(s.controller.dots(first) != .none)
    s.receive(first, .exited)
    #expect(s.controller.dots(first) == .none)
  }

  @Test func aLongResumeLineArrivesWhole() async throws {
    let store = StateStore(folder: folder), rules = String(repeating: "rule ", count: 600) + "\nlast"
    s.leave()
    var state = try #require(store.load())
    state.chats[first] = .init(sessionID: "abc", launch: Launch(arguments: ["--append-system-prompt", rules], folder: "/private/tmp", configDir: nil))
    try store.save(state)
    let next = Session(store: store, resources: Bench.resources)
    Bench.current = next.controller
    next.controller.window?.layoutIfNeeded()
    next.controller.render()
    let view = next.controller.views[first] as! TerminalView
    #expect(view.environment["STHMUX_RESUME"]?.contains(rules) == true)
    #expect(view.environment["STHMUX_RESUME"]?.hasSuffix("--resume 'abc'") == true)
    next.controller.change { $0.close(first) }
  }

  @Test(arguments: [true, false])
  func aFullScreenProgramDoesNotHideTheText(quitting: Bool) async throws {
    let view = await prompt(first)
    view.perform("text:echo older-$((40+2)); printf '\\\\033[?1049hFULL-%s' SCREEN; sleep 30\\r")
    for _ in 0..<40 where !view.readAllText().contains("FULL-SCREEN") { await Bench.settle(0.1) }
    #expect(!view.readAllText().contains("older-42"))
    if quitting { s.leave() } else { s.controller.close(first, asking: false) }
    let text = try String(contentsOf: #require(StateStore(folder: folder).textFile(for: first)), encoding: .utf8)
    #expect(text.contains("older-42"))
    #expect(!text.contains("FULL-SCREEN"))
  }

  @Test func aBusyProgramDoesNotWipeTheTextWhileQuitting() async throws {
    let view = await prompt(first)
    view.perform("text:echo keep-$((40+2)); while :; do printf '\\\\033[J'; sleep 0.002; done\\r")
    for _ in 0..<40 where !view.readAllText().contains("keep-42") { await Bench.settle(0.1) }
    await Bench.settle(0.1)
    s.leave()
    let text = try String(contentsOf: #require(StateStore(folder: folder).textFile(for: first)), encoding: .utf8)
    #expect(text.contains("keep-42"))
  }

  @Test(arguments: [(300.0, true), (240.0, false), (240.0, true)])
  func chatsComeBackWhateverTheSidePanelLooksLike(width: Double, open: Bool) throws {
    let store = StateStore(folder: folder)
    s.leave()
    var state = try #require(store.load())
    state.chats[first] = .init(sessionID: "abc", launch: Launch(arguments: ["--append-system-prompt", "one\ntwo"], folder: "/private/tmp", configDir: nil))
    (state.sideWidth, state.sideOpen) = (width, open)
    try store.save(state)
    let next = Session(store: store, resources: Bench.resources)
    Bench.current = next.controller
    next.controller.window?.layoutIfNeeded()
    next.controller.render()
    let view = next.controller.views[first] as! TerminalView
    #expect(view.environment["STHMUX_TAB"] == first.uuidString)
    #expect(view.environment["STHMUX_RESUME"]?.contains("--resume 'abc'") == true)
    #expect(next.controller.sideOpen == open)
    #expect(Double(next.controller.sideWidth) == width)
    next.controller.change { $0.close(first) }
  }

  @Test func onlyOneCopyMayUseTheState() throws {
    let one = StateStore(folder: folder), two = StateStore(folder: folder)
    let lock = one.lock()
    #expect(lock != nil)
    #expect(two.lock() == nil)
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { lock?.release() }
    #expect(two.lock(within: 3) != nil)
  }

  @Test func quittingAsksWheneverSomethingIsRunning() async {
    let view = s.controller.views[second] as! TerminalView
    for item in [first, second] {
      let view = s.controller.views[item] as! TerminalView
      for _ in 0..<100 where !view.readAllText().contains("❯") { await Bench.settle(0.1) }
    }
    #expect(s.quitQuestion == nil)
    view.perform("text:sleep 30\\r")
    for _ in 0..<40 where s.quitQuestion == nil { await Bench.settle(0.1) }
    #expect(s.quitQuestion?.contains("A program is running in 1 tab.") == true)
    turn(second)
    #expect(s.quitQuestion?.contains("Claude is working in 1 tab.") == true)
    s.receive(second, hook("PermissionRequest", tool: "Write"))
    #expect(s.quitQuestion?.contains("Claude is working in 1 tab.") == true)
    s.receive(second, hook("Stop"))
    #expect(s.quitQuestion?.contains("Claude is open in 1 tab.") == true)
    #expect(s.quitQuestion?.contains("working") == false)
    turn(first)
    #expect(s.quitQuestion?.contains("Claude is working in 1 tab. Claude is open in 1 tab.") == true)
    s.receive(first, .exited)
    s.receive(second, .exited)
    #expect(s.quitQuestion?.contains("Claude is") != true)
  }

  @Test func quittingAtOnceKeepsTheOldText() throws {
    let store = StateStore(folder: folder)
    try store.saveText("old words\n", for: first)
    s.leave()
    #expect(try String(contentsOf: store.textFile(for: first)!, encoding: .utf8) == "old words\n")
  }

  private func prompt(_ item: ItemID) async -> TerminalView {
    let view = s.controller.views[item] as! TerminalView
    for _ in 0..<100 where !view.readAllText().contains("❯") || !view.isSettled { await Bench.settle(0.1) }
    return view
  }

  @Test func aTabYouNeverUsedDoesNotSaveItsPrompt() async throws {
    let store = StateStore(folder: folder)
    try store.saveText("old words\n", for: second)
    for item in [first, second] { _ = await prompt(item) }
    s.leave()
    #expect(store.textFile(for: first) == nil)
    #expect(try String(contentsOf: store.textFile(for: second)!, encoding: .utf8) == "old words\n")
  }

  @Test func oldTextKeepsItsColors() async throws {
    let view = await prompt(first), before = NSPasteboard.general.changeCount
    view.perform("text:printf '\\\\033[48;2;10;20;30mblue\\\\033[0m end\\\\n'\\r")
    for _ in 0..<60 where !view.readAllText().contains("\nblue end") { await Bench.settle(0.1) }
    await Bench.settle(0.2)
    s.leave()
    let text = try String(contentsOf: #require(StateStore(folder: folder).textFile(for: first)), encoding: .utf8)
    let line = text.components(separatedBy: "\n").first { $0.contains("blue") && !$0.contains("printf") }
    #expect(line?.contains("48;2;10;20;30m") == true, "\(line ?? text)")
    #expect(line?.hasSuffix(" end") == true, "\(line ?? text)")
    #expect(NSPasteboard.general.changeCount == before)
  }

  @Test func textIsSavedOneTerminalAtATime() async {
    let store = StateStore(folder: folder), start = Date()
    for item in [first, second] {
      let view = await prompt(item)
      view.perform("text:true\\r")
      for _ in 0..<60 where !view.isUsed { await Bench.settle(0.1) }
    }
    let saved = { [first, second] in [first, second].filter { store.textFile(for: $0) != nil }.count }
    s.saveNextText(at: start.addingTimeInterval(100))
    #expect(saved() == 1)
    s.saveNextText(at: start.addingTimeInterval(102))
    #expect(saved() == 2)
    store.removeTexts(except: [])
    for second in 104..<110 { s.saveNextText(at: start.addingTimeInterval(Double(second))) }
    #expect(saved() == 0)
    for second in 200..<210 { s.saveNextText(at: start.addingTimeInterval(Double(second))) }
    #expect(saved() == 0)
    (s.controller.views[first] as! TerminalView).perform("text:echo new\\r")
    await Bench.settle(0.5)
    for second in 300..<310 { s.saveNextText(at: start.addingTimeInterval(Double(second))) }
    #expect(saved() == 1)
  }

  @Test func messagesForClosedTabsAreIgnored() {
    turn(first)
    s.controller.close(first, asking: false)
    s.receive(first, hook("Stop"))
    #expect(s.chats[first] == nil)
  }

  private func reopened() -> Session {
    s.leave()
    let next = Session(store: StateStore(folder: folder), resources: nil)
    Bench.current = next.controller
    next.controller.window?.layoutIfNeeded()
    next.controller.render()
    return next
  }

  @Test func startingClaudeSetsTheFolder() {
    s.receive(first, .started(Launch(arguments: [], folder: "/usr/bin", configDir: nil)))
    #expect(s.controller.workspace.items[first]?.folder == "/usr/bin")
  }

  @Test func everythingComesBack() {
    s.controller.run(.newSide)
    s.controller.change { $0.rename($0.active, to: "Search") }
    s.controller.sideWidth = 300
    s.controller.run(.toggleSide)
    turn(first)
    let next = reopened()
    #expect(next.controller.workspace == s.controller.workspace)
    #expect(!next.controller.sideOpen)
    #expect(next.controller.sideWidth == 300)
    #expect(next.controller.window?.frame == s.controller.window?.frame)
    #expect(Set(next.controller.views.keys) == Set(s.controller.views.keys))
    let again = StateStore(folder: folder).load()
    #expect(again?.chats == [first: .init(sessionID: "one", launch: Launch(arguments: [], folder: "/tmp", configDir: nil))])
  }

  @Test func aChatIsKeptUntilItReallyReturns() {
    turn(first)
    let next = reopened()
    next.leave()
    #expect(StateStore(folder: folder).load()?.chats[first]?.sessionID == "one")
  }

  @Test func anUnusedClaudeHasNoChatToReturnTo() {
    s.receive(first, .started(Launch(arguments: ["--model", "opus"], folder: "/tmp", configDir: nil)))
    s.receive(first, hook("SessionStart"))
    s.leave()
    let chat = StateStore(folder: folder).load()?.chats[first]
    #expect(chat?.sessionID == nil)
    #expect(chat?.launch.arguments == ["--model", "opus"])
  }

  @Test func aClaudeThatWasClosedDoesNotReturn() {
    turn(first)
    s.receive(first, .exited)
    s.leave()
    #expect(StateStore(folder: folder).load()?.chats.isEmpty == true)
  }

  @Test func aClosedTabReturnsWithItsChat() {
    turn(second)
    s.controller.close(second, asking: false)
    #expect(s.controller.views[second] == nil)
    s.controller.run(.reopen)
    #expect(s.controller.workspace.focusedItem.id == second)
    s.leave()
    #expect(StateStore(folder: folder).load()?.chats[second]?.sessionID == "one")
  }

  @Test func oldTextIsSavedAndUsedOnce() async throws {
    let view = s.controller.views[first] as! TerminalView
    for _ in 0..<60 where !view.readAllText().contains("sthmux-old-text") {
      if view.title.isEmpty { view.perform("text:echo sthmux-old-text\\r") }
      await Bench.settle(0.1)
    }
    for _ in 0..<50 where !view.isSettled || !view.isUsed { await Bench.settle(0.1) }
    #expect(view.readAllText().contains("sthmux-old-text"))
    s.leave()
    let file = try #require(StateStore(folder: folder).textFile(for: first))
    #expect(try String(contentsOf: file, encoding: .utf8).contains("sthmux-old-text"))
  }

  @Test func nothingIsSavedAfterLeaving() async {
    s.leave()
    s.controller.run(.newSide)
    await Bench.settle(1.2)
    #expect(StateStore(folder: folder).load()?.workspace.sides.count == 1)
  }

  @Test func aTabFollowsItsShell() async throws {
    s.leave()
    let session = Session(store: StateStore(folder: folder), resources: Bench.resources)
    Bench.current = session.controller
    session.controller.render()
    let item = session.controller.workspace.focusedItem.id
    let view = try #require(session.controller.views[item] as? TerminalView)
    for _ in 0..<100 where !view.readAllText().contains("❯") { await Bench.settle(0.1) }
    view.perform("text:cd /usr/bin\\r")
    for _ in 0..<40 where session.controller.workspace.items[item]?.folder != "/usr/bin" { await Bench.settle(0.1) }
    #expect(session.controller.workspace.items[item]?.folder == "/usr/bin", "\(view.readAllText())")
    view.perform("text:whence -p claude\\r")
    for _ in 0..<40 where !view.readAllText().contains("Resources/bin/claude") { await Bench.settle(0.1) }
    #expect(view.readAllText().contains("Resources/bin/claude"))
  }

  private func open(_ name: String, _ text: String = "# Hi") throws -> (item: ItemID, path: String) {
    let file = folder.appending(path: name).path
    try text.write(toFile: file, atomically: true, encoding: .utf8)
    s.controller.follow(file, from: s.controller.workspace.focusedItem.id)
    let item = try #require(s.controller.workspace.items.values.first { $0.kind == .reader(path: file) }?.id)
    return (item, file)
  }

  private var focused: ItemID { s.controller.workspace.focusedItem.id }

  private func look(at item: ItemID) { s.controller.change { $0.select(item) } }

  @Test func aLinkOpensBesideAndTheTerminalKeepsTheKeyboard() throws {
    let reader = try open("a.md")
    #expect(focused == second)
    #expect(s.controller.stage.panes.count == 3)
    #expect(s.controller.title(of: reader.item) == "a.md")
    let pane = s.controller.workspace.location(of: reader.item)!.pane
    #expect(s.controller.stage.panes[pane]?.isDimmed == false)
    #expect(s.controller.stage.panes[pane]?.bar.showsPencil == true)
    let other = try open("b.md")
    #expect(s.controller.workspace.location(of: other.item)!.pane == pane)
    #expect(s.controller.stage.panes.count == 3)
  }

  @Test func otherLinksGoOutside() throws {
    var opened: [String] = [], shown: [String] = []
    s.controller.openOutside = { opened.append($0.absoluteString) }
    s.controller.reveal = { shown.append($0.path) }
    let before = s.controller.workspace
    for link in ["https://example.com/a", "/usr/bin", "/usr/bin/true", "no-such.md"] { s.controller.follow(link, from: first) }
    #expect(opened == ["https://example.com/a"])
    #expect(shown == ["/usr/bin", "/usr/bin/true"])
    #expect(s.controller.workspace == before)
    let reader = try open("a.md")
    s.controller.stage.panes[s.controller.workspace.location(of: reader.item)!.pane]?.bar.onEdit?()
    #expect(opened.last == URL(filePath: reader.path).absoluteString)
  }

  @Test func theReaderDotFollowsTheFile() async throws {
    let reader = try open("a.md")
    #expect(s.controller.dots(reader.item) == .idle)
    turn(first)
    #expect(s.controller.dots(reader.item) == .idle)
    s.receive(first, hook("PreToolUse", tool: "Write", file: reader.path))
    #expect(s.controller.dots(reader.item) == .working)
    try "# Hi\n\nmore".write(toFile: reader.path, atomically: true, encoding: .utf8)
    await Bench.settle(0.4)
    #expect(s.controller.dots(reader.item) == .working)
    s.receive(first, hook("Stop"))
    #expect(s.controller.dots(reader.item) == .done)
    let pane = s.controller.workspace.location(of: reader.item)!.pane
    #expect(s.controller.stage.panes[pane]?.hasOutline == false)
    look(at: first)
    #expect(s.controller.dot(for: s.controller.workspace.active) == .idle)
    look(at: reader.item)
    #expect(s.controller.dots(reader.item) == .idle)
  }

  @Test func aReaderComesBack() throws {
    let reader = try open("a.md")
    let next = reopened()
    #expect((next.controller.views[reader.item] as? ReaderView)?.path == reader.path)
  }

  @Test func yourShortcutsWorkInAReader() async throws {
    let reader = try open("a.md"), c = s.controller, window = c.window!
    let press = { (key: String, code: UInt16, flags: NSEvent.ModifierFlags) in
      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 1, windowNumber: window.windowNumber, context: nil,
                                   characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code)!
      _ = window.performKeyEquivalent(with: event)
    }
    look(at: reader.item)
    #expect((window.firstResponder as? NSView)?.isDescendant(of: c.views[reader.item]!) == true)
    press("j", 38, .command)
    #expect(focused == second)
    look(at: reader.item)
    press("b", 11, .command)
    #expect(!c.sideOpen)
    press("t", 17, .command)
    #expect(focused != reader.item)
    #expect(c.workspace.items[focused]?.folder == folder.path)
    look(at: reader.item)
    press("n", 45, .command)
    press("1", 18, .command)
    await Bench.settle(0.1)
    #expect(focused == reader.item)
    press("=", 24, [.command, .control])
    #expect(c.workspace.dividers(in: c.stage.bounds).count == 2)
    press("c", 8, .command)
    #expect(focused == reader.item)
    press("w", 13, .command)
    #expect(c.workspace.items[reader.item] == nil)
    press("t", 17, [.command, .control])
    await Bench.settle(0.1)
    #expect(c.workspace.items[reader.item] != nil)
  }

  @Test(arguments: ["./PLAN.md", "PLAN.md", "docs/PLAN.md", "docs/PLAN.md:3", "ABSOLUTE"])
  func commandClickOpensAFile(link: String) async throws {
    let c = s.controller, view = c.views[second] as! TerminalView
    try FileManager.default.createDirectory(at: folder.appending(path: "docs"), withIntermediateDirectories: true)
    for name in ["PLAN.md", "docs/PLAN.md"] { try "# Hi".write(to: folder.appending(path: name), atomically: true, encoding: .utf8) }
    let link = link == "ABSOLUTE" ? folder.path + "/PLAN.md" : link
    for _ in 0..<100 where !view.readAllText().contains("❯") { await Bench.settle(0.1) }
    view.perform("text:cd '\(folder.path)'; clear; echo '\(link)'\\r")
    for _ in 0..<60 where !view.readAllText().contains("\n\(link)\n") { await Bench.settle(0.1) }
    try #require(view.readAllText().contains("\n\(link)\n"), "\(view.readAllText())")
    let point = view.convert(NSPoint(x: 5 + view.cellSize.width * 2, y: view.isFlipped ? view.cellSize.height / 2 + 2 : view.bounds.height - view.cellSize.height / 2 - 2), to: nil)
    for type in [NSEvent.EventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
      let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: .command, timestamp: 1, windowNumber: c.window!.windowNumber, context: nil,
                                     eventNumber: 0, clickCount: 1, pressure: 1)!
      switch type {
      case .mouseMoved: view.mouseMoved(with: event)
      case .leftMouseDown: view.mouseDown(with: event)
      default: view.mouseUp(with: event)
      }
      await Bench.settle(0.1)
    }
    let wanted = folder.path + (link.hasPrefix("docs") ? "/docs/PLAN.md" : "/PLAN.md")
    let paths = c.workspace.items.values.compactMap { if case .reader(let path) = $0.kind { URL(filePath: path).resolvingSymlinksInPath().path } else { nil } }
    #expect(paths == [URL(filePath: wanted).resolvingSymlinksInPath().path])
  }
}
}
