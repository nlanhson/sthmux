import Testing
@testable import SthmuxCore

private func line(_ arguments: [String], id: String? = "abc", config: String? = nil) -> String {
  Launch(arguments: arguments, folder: "/x", configDir: config).resumeLine(sessionID: id)
}

@Test func plainClaude() {
  #expect(line([]) == "claude --resume 'abc'")
  #expect(line([], id: nil) == "claude")
}

@Test func keepsOptionsAndTheAccountButNotThePrompt() {
  #expect(line(["fix the bug", "--model", "opus", "--add-dir", "/a b", "/c"], config: "/Users/me/.claude-2")
    == "CLAUDE_CONFIG_DIR='/Users/me/.claude-2' claude --model 'opus' --add-dir '/a b' '/c' --resume 'abc'")
  #expect(line(["--dangerously-skip-permissions", "do it"]) == "claude --dangerously-skip-permissions --resume 'abc'")
  #expect(line(["--model=opus", "--effort=high"]) == "claude --model='opus' --effort='high' --resume 'abc'")
}

@Test func dropsOldWaysToPickAChat() {
  #expect(line(["-c"]) == line([]))
  #expect(line(["--continue", "--fork-session"]) == line([]))
  #expect(line(["-r", "old"]) == line([]))
  #expect(line(["--resume", "old", "--model", "opus"]) == "claude --model 'opus' --resume 'abc'")
  #expect(line(["--session-id", "old", "--resume=older"]) == line([]))
}

@Test func dropsWhatItDoesNotKnow() {
  #expect(line(["--brand-new-flag", "value", "--model", "opus"]) == "claude --model 'opus' --resume 'abc'")
  #expect(line(["--", "--model", "opus"]) == line([]))
  #expect(line(["--model"]) == line([]))
}

@Test func quotesEverything() {
  #expect(line(["--add-dir", "it's", "🌙 é", "$(rm -rf x)", "a;b"]) == "claude --add-dir 'it'\\''s' '🌙 é' '$(rm -rf x)' 'a;b' --resume 'abc'")
}

@Test(arguments: [(["--resume", "old"], "old"), (["-r", "old", "--model", "x"], "old"), (["--resume=old"], "old"), (["--session-id", "old"], "old"),
                  (["--resume"], nil), (["-r", "--model", "x"], nil), (["hi"], nil), (["--", "--resume", "old"], nil)] as [([String], String?)])
func knowsWhichChatItWasStartedWith(arguments: [String], id: String?) {
  #expect(Launch(arguments: arguments, folder: "/x", configDir: nil).resumedID == id)
}

@Test func aPromptIsNeverSentAgain() {
  #expect(line(["--plugin-dir", "./p", "delete the old migrations"]) == "claude --plugin-dir './p' --resume 'abc'")
  #expect(line(["--name", "x", "do it"]) == "claude --resume 'abc'")
  #expect(line(["--agents", "{}", "do it"]) == "claude --agents '{}' --resume 'abc'")
}

@Test func everyLimitOnClaudeIsKept() {
  #expect(line(["--disallowed-tools", "Bash(rm *)", "Edit"]) == "claude --disallowed-tools 'Bash(rm *)' 'Edit' --resume 'abc'")
  #expect(line(["--allowed-tools", "Read"]) == "claude --allowed-tools 'Read' --resume 'abc'")
  #expect(line(["--restricted", "--safe-mode", "--strict-mcp-config"]) == "claude --restricted --safe-mode --strict-mcp-config --resume 'abc'")
  #expect(line(["--setting-sources", "user"]) == "claude --setting-sources 'user' --resume 'abc'")
  #expect(line(["--append-system-prompt", "- Answer in Vietnamese"]) == "claude --append-system-prompt '- Answer in Vietnamese' --resume 'abc'")
  #expect(line(["--append-system-prompt", "one\ntwo"]) == "claude --append-system-prompt 'one\ntwo' --resume 'abc'")
  #expect(line(["--model"]) == "claude --resume 'abc'")
}

@Test func aLineThatCannotBeTypedIsHandedOver() {
  let typed = { Launch.typed($0) }
  #expect(typed("claude --resume 'abc'") == .init(input: "claude --resume 'abc'\n", variable: nil))
  for long in [String(repeating: "x", count: 901), "claude 'a\nb'", "claude 'a\u{1B}b'"] {
    #expect(typed(long) == .init(input: "eval \"$STHMUX_RESUME\"\n", variable: long))
  }
}
