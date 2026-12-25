import Foundation
import Testing
@testable import SthmuxCore

private func hook(_ event: String, id: String = "one", agent: String? = nil, tool: String? = nil, file: String? = nil,
                  source: String? = nil, input: String? = nil, background: [String] = []) -> ClaudeEvent {
  .hook(HookPayload(event: event, sessionID: id, agentID: agent, toolName: tool, filePath: file, source: source, input: input, backgroundTypes: background))
}

private let launch = Launch(arguments: [], folder: "/a", configDir: nil)

private func state(_ events: ClaudeEvent..., seen: Bool = false) -> ClaudeState {
  var state = ClaudeState()
  for event in [.started(launch), hook("SessionStart")] + events { state.apply(event, seen: seen) }
  return state
}

private let busy = [hook("UserPromptSubmit")]

@Test func startsQuiet() {
  #expect(ClaudeState().status == .none)
  #expect(state().status == .idle)
  #expect(state().sessionID == "one")
}

@Test func aPromptMeansWorkingAndStopMeansDone() {
  #expect(state(hook("UserPromptSubmit")).status == .working)
  #expect(state(hook("UserPromptSubmit"), hook("Stop")).status == .done)
  #expect(state(hook("UserPromptSubmit"), hook("Stop"), seen: true).status == .idle)
  #expect(state(hook("UserPromptSubmit"), hook("StopFailure")).status == .done)
}

@Test func itSaysWhetherItIsDoneOrAsking() {
  let asked = [hook("UserPromptSubmit"), hook("PermissionRequest", tool: "Write")]
  #expect(state().need == nil)
  #expect(state(hook("UserPromptSubmit")).need == nil)
  #expect(state(hook("UserPromptSubmit"), hook("Stop")).need == .finished)
  #expect(state(hook("UserPromptSubmit"), hook("StopFailure")).need == .finished)
  #expect(state(asked[0], asked[1]).need == .question)
  #expect(state(asked[0], asked[1], seen: true).need == nil)
  #expect(state(asked[0], asked[1], hook("PostToolUse", tool: "Write")).need == nil)
  #expect(state(asked[0], asked[1], hook("Stop")).need == .finished)
  #expect(state(hook("UserPromptSubmit"), hook("Stop"), hook("PermissionRequest", agent: "a", tool: "Bash")).need == .question)
}

@Test func lookingClearsDoneOnly() {
  var done = state(hook("UserPromptSubmit"), hook("Stop"))
  done.markSeen()
  #expect(done.status == .idle)
  var working = state(hook("UserPromptSubmit"))
  working.markSeen()
  #expect(working.status == .working)
}

@Test(arguments: ["subagent", "workflow", "teammate"])
func waitingForItsOwnHelpersIsStillWorking(type: String) {
  #expect(state(hook("UserPromptSubmit"), hook("Stop", background: ["shell", type])).status == .working)
}

@Test(arguments: ["shell", "monitor", "something new"])
func aBackgroundCommandDoesNotCount(type: String) {
  #expect(state(hook("UserPromptSubmit"), hook("Stop", background: [type])).status == .done)
}

@Test func aQuestionNeedsYouAndTheAnswerResumes() {
  let asked = state(hook("UserPromptSubmit"), hook("PreToolUse", tool: "Write"), hook("PermissionRequest", tool: "Write"))
  #expect(asked.status == .done)
  var answered = asked
  answered.apply(hook("PostToolUse", tool: "Write"), seen: false)
  #expect(answered.status == .working)
  var looked = asked
  looked.markSeen()
  #expect(looked.status == .idle)
  looked.apply(hook("PostToolUse", tool: "Write"), seen: true)
  #expect(looked.status == .working)
}

@Test func aHelperCanAskButNeverFinishes() {
  #expect(state(hook("UserPromptSubmit"), hook("PermissionRequest", agent: "h")).status == .done)
  #expect(state(hook("UserPromptSubmit"), hook("Stop", agent: "h")).status == .working)
  #expect(state(hook("UserPromptSubmit"), hook("SubagentStop", agent: "h")).status == .working)
  #expect(state(hook("UserPromptSubmit"), hook("Stop"), hook("SubagentStop", agent: "h")).status == .done)
}

@Test func twoHelpersAskingAtOnce() {
  var s = state(hook("UserPromptSubmit"), hook("PreToolUse", agent: "a", tool: "WebFetch", input: "1"), hook("PermissionRequest", agent: "a", tool: "WebFetch", input: "1"),
                hook("PreToolUse", agent: "b", tool: "WebFetch", input: "2"), hook("PermissionRequest", agent: "b", tool: "WebFetch", input: "2"))
  #expect(s.status == .done)
  for event in [hook("PostToolUse", agent: "c", tool: "Read"), hook("PostToolUse", agent: "a", tool: "WebFetch", input: "1"),
                hook("PostToolBatch", agent: "a"), hook("PostToolUse", tool: "Agent")] {
    s.apply(event, seen: false)
    #expect(s.status == .done)
  }
  s.apply(hook("PostToolBatch", agent: "b"), seen: false)
  #expect(s.status == .working)
}

@Test func twoQuestionsFromOneClaude() {
  var s = state(hook("UserPromptSubmit"), hook("PermissionRequest", tool: "WebFetch", input: "1"), hook("PermissionRequest", tool: "WebFetch", input: "2"))
  s.apply(hook("PostToolUse", tool: "WebFetch", input: "1"), seen: false)
  #expect(s.status == .done)
  s.markSeen()
  s.apply(hook("PostToolUse", agent: "x", tool: "Read"), seen: true)
  #expect(s.status == .idle)
  s.apply(hook("PostToolBatch"), seen: false)
  #expect(s.status == .working)
}

@Test func aHelperThatEndsNoLongerAsks() {
  #expect(state(hook("UserPromptSubmit"), hook("PermissionRequest", agent: "a"), hook("SubagentStop", agent: "a")).status == .working)
  #expect(state(hook("UserPromptSubmit"), hook("PermissionRequest", agent: "a"), hook("Stop"), hook("UserPromptSubmit")).status == .working)
}

@Test func knowsWhenItIsBusy() {
  #expect(!state().isBusy)
  #expect(state(hook("UserPromptSubmit")).isBusy)
  #expect(state(hook("UserPromptSubmit"), hook("PermissionRequest"), seen: true).isBusy)
  #expect(!state(hook("UserPromptSubmit"), hook("Stop")).isBusy)
}

@Test func aHelperAskingAfterTheTurnGoesBackToWorking() {
  let waiting = state(hook("UserPromptSubmit"), hook("Stop", background: ["subagent"]), hook("PermissionRequest", agent: "h"),
                      hook("PostToolUse", agent: "h"))
  #expect(waiting.status == .working)
}

@Test func escapeStopsAndLateToolsAreIgnored() {
  #expect(state(hook("UserPromptSubmit"), hook("Interrupt")).status == .idle)
  #expect(state(hook("UserPromptSubmit"), hook("Interrupt"), hook("PostToolUse")).status == .idle)
  #expect(state(hook("UserPromptSubmit"), hook("PermissionRequest"), hook("Interrupt")).status == .idle)
}

@Test func aNewChatIsTakenOnlyAfterTheOldOneEnds() {
  let cleared = state(hook("SessionEnd"), hook("SessionStart", id: "two", source: "clear"))
  #expect(cleared.sessionID == "two")
  #expect(cleared.status == .idle)
  let copied = state(hook("UserPromptSubmit"), hook("SessionStart", id: "two"), hook("Stop", id: "two"))
  #expect(copied.sessionID == "one")
  #expect(copied.status == .working)
}

@Test func knowsIfThereIsAChatToComeBackTo() {
  #expect(!state().hasPrompt)
  #expect(state(hook("UserPromptSubmit")).hasPrompt)
  #expect(!state(hook("UserPromptSubmit"), hook("SessionEnd"), hook("SessionStart", id: "two")).hasPrompt)
}

@Test(arguments: ["resume", "fork"])
func aResumedOrBranchedChatCanComeBack(source: String) {
  #expect(state(hook("SessionEnd"), hook("SessionStart", id: "two", source: source)).hasPrompt)
}

@Test func leavingClearsEverything() {
  for events in [[], [hook("UserPromptSubmit")], [hook("UserPromptSubmit"), hook("Stop")]] {
    var s = state()
    events.forEach { s.apply($0, seen: false) }
    s.apply(.exited, seen: false)
    #expect(s == ClaudeState())
    s.apply(hook("SessionStart", id: "copy"), seen: false)
    s.apply(hook("UserPromptSubmit", id: "copy"), seen: false)
    #expect(s == ClaudeState())
  }
}

@Test func remembersFilesOfThisTurn() {
  var s = state(hook("UserPromptSubmit"), hook("PreToolUse", tool: "Write", file: "/a/PLAN.md"), hook("PostToolUse", agent: "h", tool: "Edit", file: "/a/b.md"))
  #expect(s.files == ["/a/PLAN.md", "/a/b.md"])
  s.apply(hook("PreToolUse", tool: "Read", file: "/a/c.md"), seen: false)
  #expect(s.files.count == 2)
  s.apply(hook("Stop"), seen: false)
  #expect(s.files.count == 2)
  s.apply(hook("UserPromptSubmit"), seen: false)
  #expect(s.files.isEmpty)
}

@Test func readsWhatClaudeSends() throws {
  let text = """
  {"tab":"6F1B1E1C-6A0E-4F5B-9C54-0B6B2B0C8E11","kind":"hook","payload":{"session_id":"abc","hook_event_name":"Stop","cwd":"/x",
   "background_tasks":[{"id":"1","type":"subagent","status":"running"}],"tool_name":"Write","tool_input":{"file_path":"/x/a.md","content":"hi"}}}
  """
  let message = try #require(ClaudeMessage(Data(text.utf8)))
  #expect(message.tab.uuidString.hasPrefix("6F1B1E1C"))
  #expect(message.event == .hook(HookPayload(event: "Stop", sessionID: "abc", agentID: nil, toolName: "Write", filePath: "/x/a.md",
                                             source: nil, input: nil, backgroundTypes: ["subagent"])))
  let start = #"{"tab":"6F1B1E1C-6A0E-4F5B-9C54-0B6B2B0C8E11","kind":"started","launch":{"arguments":["-c"],"folder":"/x"}}"#
  #expect(ClaudeMessage(Data(start.utf8))?.event == .started(Launch(arguments: ["-c"], folder: "/x", configDir: nil)))
  for bad in ["", "{", "{}", #"{"tab":"x","kind":"exited"}"#, #"{"tab":"6F1B1E1C-6A0E-4F5B-9C54-0B6B2B0C8E11","kind":"odd"}"#,
              #"{"tab":"6F1B1E1C-6A0E-4F5B-9C54-0B6B2B0C8E11","kind":"hook","payload":{"tool_input":3}}"#] {
    #expect(ClaudeMessage(Data(bad.utf8)) == nil)
  }
}

@Test func aStopThatIsNotTheEndGoesBackToWorking() {
  let onward = state(hook("UserPromptSubmit"), hook("Stop"), hook("PreToolUse", tool: "Read"))
  #expect(onward.status == .working)
  #expect(onward.isBusy)
  let asking = state(hook("UserPromptSubmit"), hook("Stop"), hook("PermissionRequest", tool: "Bash"))
  #expect(asking.status == .done)
  #expect(asking.isBusy)
  #expect(state(hook("UserPromptSubmit"), hook("Stop"), hook("PreToolUse", agent: "h", tool: "Read")).status == .done)
}

@Test func aHelpersQuestionStaysOpenWhenTheTurnMovesOn() {
  for next in [hook("Stop", background: ["subagent"]), hook("UserPromptSubmit")] {
    var s = state(hook("UserPromptSubmit"), hook("PermissionRequest", agent: "a", tool: "Bash"), next)
    #expect(s.status == .done)
    s.apply(hook("PostToolBatch", agent: "a"), seen: false)
    #expect(s.status == .working)
  }
}

@Test func aHelperCanAskAfterTheTurnWasStopped() {
  var s = state(hook("UserPromptSubmit"), hook("Interrupt"), hook("PermissionRequest", agent: "a", tool: "Bash"))
  #expect(s.status == .done)
  #expect(s.isBusy)
  s.apply(hook("PostToolUse", agent: "a", tool: "Bash"), seen: false)
  #expect(s.status == .idle)
  #expect(!s.isBusy)
}

@Test func theChatIsKnownEvenIfItsStartWasMissed() {
  var s = ClaudeState()
  for event in [.started(launch), hook("UserPromptSubmit", id: "late")] { s.apply(event, seen: false) }
  #expect(s.sessionID == "late")
  #expect(s.status == .working)
  #expect(s.hasPrompt)
}

@Test(arguments: 0..<300)
func randomHooksNeverLeaveAnOddState(seed: Int) {
  var dice = Dice(state: UInt64(seed)), s = ClaudeState()
  let names = ["SessionStart", "SessionEnd", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest", "Elicitation",
               "ElicitationResult", "Stop", "StopFailure", "Interrupt", "PostToolBatch", "SubagentStop", "Else"]
  for _ in 0..<200 {
    let agent = Bool.random(using: &dice) ? ["a", "b"].randomElement(using: &dice) : nil
    let event: ClaudeEvent = switch Int.random(in: 0..<40, using: &dice) {
    case 0: .started(launch)
    case 1: .exited
    default: hook(names.randomElement(using: &dice)!, id: ["one", "two"].randomElement(using: &dice)!, agent: agent, tool: ["Bash", "Write"].randomElement(using: &dice),
                  input: ["1", "2"].randomElement(using: &dice), background: Bool.random(using: &dice) ? ["subagent"] : [])
    }
    s.apply(event, seen: Bool.random(using: &dice))
    if Bool.random(using: &dice) { s.markSeen() }
    #expect((s.launch == nil) == (s.status == .none))
    #expect(s.status != .working || s.isBusy)
  }
  s.apply(.exited, seen: true)
  #expect(s == ClaudeState())
}

@Test func aGuessedChatGivesWayToTheRealOne() {
  var s = ClaudeState()
  for event in [.started(launch), hook("PostToolUse", id: "background"), hook("UserPromptSubmit", id: "background"), hook("SessionStart", id: "mine"),
                hook("UserPromptSubmit", id: "mine"), hook("PostToolUse", id: "background"), hook("PermissionRequest", id: "mine")] {
    s.apply(event, seen: false)
  }
  #expect(s.sessionID == "mine")
  #expect(s.status == .done)
  #expect(s.hasPrompt)
  s.apply(hook("SessionStart", id: "copy"), seen: false)
  #expect(s.sessionID == "mine")
}
