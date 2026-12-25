import AppKit
import SthmuxCore
import Testing
@testable import SthmuxApp

extension WindowTests {
  private func flood(_ script: String) async -> TerminalView {
    c.run(.newItem)
    let view = c.views[c.workspace.focusedItem.id] as! TerminalView
    for _ in 0..<100 where !view.isSettled { await Bench.settle(0.05) }
    view.perform("text:exec perl -e '" + script.replacingOccurrences(of: "\\", with: "\\\\") + "'\\r")
    return view
  }

  @Test(.timeLimit(.minutes(1)), arguments: ["$i=0;while(1){$i++;print qq(\\e]0;t$i\\a)}", "while(1){print qq(\\a\\e]7;file://localhost/tmp\\a\\e]7;file://localhost/usr\\a\\e]133;D;0\\a)}", "while(1){print qq(hello world\\n)}"])
  func aNoisyProgramDoesNotFreezeTheApp(script: String) async {
    let view = await flood(script)
    var slowest = 0.0
    for _ in 0..<20 {
      let start = Date()
      await Bench.settle(0.02)
      slowest = max(slowest, Date().timeIntervalSince(start))
    }
    #expect(slowest < 0.5)
    let start = Date()
    c.change { $0.close(view.item) }
    #expect(Date().timeIntervalSince(start) < 2)
  }

  @Test(.timeLimit(.minutes(1))) func closingWhileManyOthersTalkDoesNotFreeze() {
    for _ in 0..<30 { c.run(.newSide) }
    let start = Date()
    for _ in 0..<29 { c.change { $0.closeSide($0.sides.last!.id) } }
    #expect(Date().timeIntervalSince(start) < 20)
    #expect(c.views.count == 2)
  }

  @Test func aProgramThatRefusesToStopDoesNotFreezeTheApp() async {
    let view = await flood("$SIG{HUP}=q(IGNORE);print qq(stay-),6*7,qq(\\n);sleep 20 for 1..2")
    for _ in 0..<60 where !view.readAllText().contains("stay-42") { await Bench.settle(0.05) }
    #expect(view.readAllText().contains("stay-42"))
    let start = Date()
    c.change { $0.close(view.item) }
    #expect(Date().timeIntervalSince(start) < 2)
  }

  @Test func aTitleIsShownSoon() async {
    let view = await flood("$|=1;print qq(\\e]0;Fix login\\a\\e]7;file://localhost/usr/bin\\a);sleep 9")
    c.titles = { [c] in ($0 == view.item) ? (c.views[$0] as? TerminalView)?.title : nil }
    for _ in 0..<60 where c.title(of: view.item) != "Fix login" { await Bench.settle(0.05) }
    await Bench.settle(0.1)
    let bar = c.stage.panes[c.workspace.focusedPane.id]!.bar
    #expect(bar.tabs.last?.title == "Fix login")
    #expect(bar.tabs.last?.hint.contains("/usr/bin") == true)
  }
}
