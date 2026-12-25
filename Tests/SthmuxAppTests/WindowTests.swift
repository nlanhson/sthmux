import AppKit
import Setup
import SthmuxCore
import Testing
@testable import SthmuxApp

@MainActor
enum Bench {
  static weak var current: WindowController?

  static let shell: URL = {
    setup()
    return URL(filePath: ProcessInfo.processInfo.environment["ZDOTDIR"]!)
  }()

  static let resources: URL = {
    let copy = shell.appending(path: "Resources"), start = copy.appending(path: "shell/.zshenv")
    try? FileManager.default.copyItem(at: project.appending(path: "Resources"), to: copy)
    let text = (try? String(contentsOf: start, encoding: .utf8)) ?? ""
    precondition(text.contains("unset ZDOTDIR"))
    try? text.replacingOccurrences(of: "unset ZDOTDIR", with: "export ZDOTDIR='\(shell.path)'").write(to: start, atomically: true, encoding: .utf8)
    return copy
  }()

  static let started: Void = {
    setup()
    NSApplication.shared.setActivationPolicy(.prohibited)
    Engine.shared.start { current?.handle($0, $1) ?? false }
  }()

  static func controller() -> WindowController {
    started
    let controller = WindowController(workspace: Workspace(folder: "/tmp"), frame: nil)
    controller.window?.layoutIfNeeded()
    controller.render()
    current = controller
    return controller
  }

  static func settle(_ seconds: Double = 0.3) async { try? await Task.sleep(for: .seconds(seconds)) }
}

@MainActor
@Suite(.serialized)
struct WindowTests {
  let c = Bench.controller()

  private var focusedView: NSView? { c.window?.firstResponder as? NSView }
  private func expectFocus(_ line: SourceLocation = #_sourceLocation) {
    #expect(focusedView === c.views[c.workspace.focusedItem.id], sourceLocation: line)
  }

  @Test func theNewestPaneOrTabHasTheKeyboard() {
    expectFocus()
    c.run(.split(.right))
    expectFocus()
    c.run(.newItem)
    expectFocus()
    c.run(.split(.bottom))
    expectFocus()
    #expect(c.stage.panes.count == 3)
    #expect(c.views.count == 4)
    c.run(.focus(.left))
    expectFocus()
  }

  @Test func onlyOtherPanesAreDimmed() {
    c.run(.split(.right))
    let focus = c.workspace.activeSide.focus
    #expect(c.stage.panes.allSatisfy { $0.value.isDimmed == ($0.key != focus) })
    c.run(.zoom)
    #expect(c.stage.panes.keys.map { $0 } == [focus])
    #expect(c.stage.panes[focus]?.isDimmed == false)
    #expect(c.stage.panes[focus]?.frame == c.stage.bounds)
    c.run(.zoom)
    #expect(c.stage.panes.count == 2)
  }

  @Test func zoomEndsWhenTheLayoutChanges() {
    c.run(.split(.right))
    c.run(.zoom)
    c.run(.split(.bottom))
    #expect(c.stage.panes.count == 3)
  }

  @Test func terminalsMoveButAreNeverRebuilt() {
    let first = c.workspace.focusedItem.id, view = c.views[first]
    c.run(.split(.right))
    c.run(.newSide)
    c.run(.side(0))
    c.run(.focus(.left))
    #expect(c.workspace.focusedItem.id == first)
    #expect(c.views[first] === view)
    expectFocus()
  }

  @Test func hiddenTerminalsHaveTheirRealSize() {
    c.run(.newSide)
    c.run(.split(.right))
    let hidden = c.workspace.items(in: c.workspace.sides[0].id)[0]
    #expect(c.views[hidden]?.frame.width == c.stage.bounds.width)
    #expect(c.views[hidden]?.frame.height == c.stage.bounds.height - 28)
  }

  @Test func closingRemovesTheTerminal() {
    let first = c.workspace.focusedItem.id
    c.run(.newItem)
    let second = c.workspace.focusedItem.id
    c.close(second, asking: false)
    #expect(c.views[second] == nil)
    #expect(c.workspace.focusedItem.id == first)
    expectFocus()
    c.close(first, asking: false)
    #expect(c.views.count == 1)
    expectFocus()
  }

  @Test func theSidePanelOpensAndCloses() async {
    #expect(c.stage.frame.minX == 240)
    c.run(.toggleSide)
    await Bench.settle()
    #expect(c.stage.frame.minX == 0)
    #expect(c.stage.frame.width == c.window!.contentView!.bounds.width)
    #expect(c.side.isHidden)
    c.run(.toggleSide)
    await Bench.settle()
    #expect(c.stage.frame.minX == 240)
    #expect(!c.side.isHidden)
  }

  @Test func theOutlineAndDotsFollowClaude() {
    let first = c.workspace.focusedItem.id
    c.run(.split(.right))
    c.dots = { $0 == first ? .done : .working }
    c.render()
    let pane = c.workspace.location(of: first)!.pane
    #expect(c.stage.panes[pane]?.hasOutline == true)
    #expect(c.stage.panes[c.workspace.activeSide.focus]?.hasOutline == false)
    #expect(c.side.rows[0].dot == .done)
    c.dots = { _ in .none }
    c.render()
    #expect(c.side.rows[0].dot == .idle)
    #expect(c.stage.panes[pane]?.hasOutline == false)
  }

  @Test func aNewTabStartsInTheSameFolderUnlessItIsGone() {
    c.change { $0.setFolder("/usr/bin", of: $0.focusedItem.id) }
    c.run(.newItem)
    #expect(c.workspace.focusedItem.folder == "/usr/bin")
    c.change { $0.setFolder("/no/such/folder", of: $0.focusedItem.id) }
    c.run(.newSide)
    #expect(c.workspace.focusedItem.folder == NSHomeDirectory())
  }

  @Test func terminalsCanGoAwayAtAnyTime() async {
    for _ in 0..<12 {
      let other = Bench.controller()
      other.run(.split(.right))
      other.run(.newItem)
      await Bench.settle(0.02)
    }
    await Bench.settle(0.1)
    #expect(c.views.count == 1)
  }

  @Test func aTitleDuringSetupDoesNotStartMoreTerminals() {
    let make = c.makeTerminal
    var made = 0
    c.makeTerminal = { [c] item in
      made += 1
      if made < 5 { c.render() }
      return make(item)
    }
    c.run(.newItem)
    #expect(made == 1)
    #expect(c.views.count == 2)
  }

  @Test func aProgramCanAskOnlyOneThingAtATime() {
    let view = c.views[c.workspace.focusedItem.id]!
    var answers: [Bool] = []
    for _ in 0..<3 { Clipboard.ask(view, "Read?", "", "", "Allow", isPaste: false) { answers.append($0) } }
    #expect(answers == [false, false])
    let sheet = c.window!.attachedSheet!
    #expect(sheet.defaultButtonCell?.title == "Don't Allow")
    c.window!.endSheet(sheet, returnCode: .alertFirstButtonReturn)
    #expect(answers == [false, false, false])
  }
}
