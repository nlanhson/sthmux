import Foundation

public struct HookPayload: Equatable, Sendable {
  public var event: String
  public var sessionID: String?
  public var agentID: String?
  public var toolName: String?
  public var filePath: String?
  public var source: String?
  public var input: String?
  public var backgroundTypes: [String]
}

extension HookPayload: Decodable {
  private enum Key: String, CodingKey { case hook_event_name, session_id, agent_id, tool_name, tool_input, source, input, background_tasks }
  private struct Input: Decodable { let file_path: String? }
  private struct Task: Decodable { let type: String? }

  public init(from decoder: any Decoder) throws {
    let box = try decoder.container(keyedBy: Key.self)
    event = try box.decode(String.self, forKey: .hook_event_name)
    let text = { (key: Key) in (try? box.decodeIfPresent(String.self, forKey: key)) ?? nil }
    (sessionID, agentID, toolName, source, input) = (text(.session_id), text(.agent_id), text(.tool_name), text(.source), text(.input))
    filePath = (try? box.decodeIfPresent(Input.self, forKey: .tool_input))??.file_path
    backgroundTypes = ((try? box.decodeIfPresent([Task].self, forKey: .background_tasks)) ?? nil)?.compactMap(\.type) ?? []
  }
}

public enum ClaudeEvent: Equatable, Sendable { case started(Launch), exited, hook(HookPayload) }

public struct ClaudeMessage: Sendable {
  public let tab: ItemID
  public let event: ClaudeEvent

  private struct Envelope: Decodable {
    let tab: UUID
    let kind: String
    let launch: Launch?
    let payload: HookPayload?
  }

  public init?(_ data: Data) {
    guard let raw = try? JSONDecoder().decode(Envelope.self, from: data) else { return nil }
    tab = raw.tab
    switch raw.kind {
    case "started":
      guard let launch = raw.launch else { return nil }
      event = .started(launch)
    case "exited": event = .exited
    case "hook":
      guard let payload = raw.payload else { return nil }
      event = .hook(payload)
    default: return nil
    }
  }
}

public enum Status: String, Codable, Sendable { case none, idle, working, done }

public enum Need: Equatable, Sendable { case finished, question }

public struct ClaudeState: Equatable, Sendable {
  private static let helpers: Set<String> = ["subagent", "workflow", "teammate"]
  private static let writers: Set<String> = ["Write", "Edit", "MultiEdit"]

  public private(set) var status = Status.none
  public private(set) var sessionID: String?
  public private(set) var launch: Launch?
  public private(set) var files: Set<String> = []
  public private(set) var hasPrompt = false
  private var isOpen = false
  private var isGuess = false
  private var hasEnded = false
  private var questions: Set<Question> = []

  private struct Question: Hashable, Sendable {
    var agent, tool, input: String?
  }

  public init() {}

  public var isBusy: Bool { isOpen || !questions.isEmpty }

  public var need: Need? { status != .done ? nil : questions.isEmpty ? .finished : .question }

  public mutating func markSeen() { if status == .done { status = .idle } }

  public mutating func apply(_ event: ClaudeEvent, seen: Bool) {
    switch event {
    case .started(let launch):
      self = ClaudeState()
      (self.launch, status) = (launch, .idle)
    case .exited: self = ClaudeState()
    case .hook(let hook): if launch != nil { apply(hook, seen: seen) }
    }
  }

  private mutating func apply(_ hook: HookPayload, seen: Bool) {
    if hook.event == "SessionStart", hook.agentID == nil, sessionID == nil || hasEnded || (isGuess && hook.sessionID != sessionID) { return take(hook) }
    if sessionID == nil, hook.agentID == nil, hook.event != "SessionEnd" { (sessionID, isGuess) = (hook.sessionID, true) }
    guard hook.sessionID == sessionID else { return }
    let needsYou = seen ? Status.idle : .done, question = Question(agent: hook.agentID, tool: hook.toolName, input: hook.input)
    switch hook.event {
    case "UserPromptSubmit":
      (isOpen, hasPrompt, files) = (true, true, [])
      keepHelpersQuestions()
    case "PreToolUse", "PostToolUse", "PostToolUseFailure", "ElicitationResult":
      if let path = hook.filePath, ClaudeState.writers.contains(hook.toolName ?? "") { files.insert(path) }
      if hook.event == "PreToolUse" {
        if hook.agentID == nil { isOpen = true }
        goOn()
      } else {
        goOn(answered: questions.remove(question) != nil)
      }
    case "PostToolBatch", "SubagentStop":
      let left = questions.filter { $0.agent != hook.agentID }, answered = left != questions
      questions = left
      goOn(answered: answered)
    case "PermissionRequest", "Elicitation":
      if hook.agentID == nil { isOpen = true }
      questions.insert(question)
      status = needsYou
    case "Stop" where hook.agentID == nil:
      if hook.backgroundTypes.contains(where: ClaudeState.helpers.contains) {
        isOpen = true
        keepHelpersQuestions()
      } else {
        close(needsYou)
      }
    case "StopFailure" where hook.agentID == nil: close(needsYou)
    case "Interrupt": close(.idle)
    case "SessionEnd": hasEnded = true
    default: break
    }
  }

  private mutating func goOn(answered: Bool = false) {
    guard questions.isEmpty else { return }
    if isOpen { status = .working } else if answered { status = .idle }
  }

  private mutating func keepHelpersQuestions() {
    questions = questions.filter { $0.agent != nil }
    if questions.isEmpty { status = .working }
  }

  private mutating func close(_ last: Status) { (status, isOpen, questions) = (last, false, []) }

  private mutating func take(_ hook: HookPayload) {
    close(.idle)
    (files, hasEnded, isGuess) = ([], false, false)
    (sessionID, hasPrompt) = (hook.sessionID, hook.source == "resume" || hook.source == "fork")
  }
}
