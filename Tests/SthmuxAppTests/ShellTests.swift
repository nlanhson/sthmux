import Foundation
import SthmuxCore
import Testing
@testable import SthmuxApp

let project = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

private final class Home {
  let url = URL(filePath: "/tmp/sthmux-\(UUID().uuidString.prefix(8)) é")
  let bin: URL
  var events: [ClaudeEvent] = []
  var link: ClaudeLink!
  let tab = UUID()

  init() throws {
    bin = url.appending(path: "tools")
    try FileManager.default.createDirectory(at: url.appending(path: ".local/bin"), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: project.appending(path: "Resources/bin"), to: bin)
    try FileManager.default.copyItem(at: project.appending(path: "Resources/shell"), to: url.appending(path: "shell"))
    let hook = Bundle(for: Home.self).bundleURL.deletingLastPathComponent().appending(path: "sthmux-hook")
    try FileManager.default.copyItem(at: hook, to: bin.appending(path: "sthmux-hook"))
    try write(".zshrc", "export PATH=\"$HOME/.local/bin:$PATH\"\nalias claude2='CLAUDE_CONFIG_DIR=$HOME/.claude-2 claude'\n")
    link = ClaudeLink(bin: bin, shell: url.appending(path: "shell"), folder: url) { [weak self] tab, event in
      if tab == self?.tab { self?.events.append(event) }
    }
  }

  deinit { try? FileManager.default.removeItem(at: url) }

  func write(_ name: String, _ text: String, runs: Bool = false) throws {
    let file = url.appending(path: name)
    try text.write(to: file, atomically: true, encoding: .utf8)
    if runs { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }
  }

  @MainActor
  func shell(_ input: String, replay: URL? = nil, more: [String: String] = [:]) async throws -> String {
    let process = Process(), inlet = Pipe(), output = url.appending(path: UUID().uuidString)
    FileManager.default.createFile(atPath: output.path, contents: nil)
    process.executableURL = URL(filePath: "/bin/zsh")
    process.arguments = ["-il"]
    process.currentDirectoryURL = url
    process.environment = ["HOME": url.path, "PATH": "/usr/bin:/bin", "TERM": "xterm"]
      .merging(link.environment(for: tab, replay: replay)) { $1 }.merging(more) { $1 }
    (process.standardOutput, process.standardInput, process.standardError) = (try FileHandle(forWritingTo: output), inlet, FileHandle.nullDevice)
    try process.run()
    inlet.fileHandleForWriting.write(Data((input + "\nexit\n").utf8))
    try inlet.fileHandleForWriting.close()
    for _ in 0..<200 where process.isRunning { try await Task.sleep(for: .milliseconds(50)) }
    if process.isRunning { process.terminate() }
    try await Task.sleep(for: .milliseconds(150))
    let data = try Data(contentsOf: output)
    return String(decoding: data, as: UTF8.self)
  }
}

@MainActor
@Suite(.serialized)
struct ShellTests {
  private let onTerminal = "script -q /dev/null "

  @Test func sthmuxComesFirstEvenWhenTheOwnersPathDoesNot() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\n", runs: true)
    let out = try await home.shell("whence -p claude; echo \"[$ZDOTDIR][$HISTFILE]\"")
    #expect(out.contains(home.bin.path + "/claude"))
    #expect(out.contains("[][\(home.url.path)/.zsh_history]"))
  }

  @Test func everyWordReachesTheRealClaude() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\nfor a in \"$@\"; do printf '<%s>' \"$a\"; done\nexit 7\n", runs: true)
    let out = try await home.shell(onTerminal + "claude --model opus \"a b\" 'it'\\''s' ''; echo \"code $?\"")
    #expect(out.contains("<--settings><\(home.bin.path)/hooks.json><--model><opus><a b><it's><>"))
    let folder = home.url.resolvingSymlinksInPath().path
    #expect(home.events.count == 2)
    guard case .started(let launch) = home.events.first else { Issue.record("no start"); return }
    #expect(launch.arguments == ["--model", "opus", "a b", "it's", ""])
    #expect(URL(filePath: launch.folder).resolvingSymlinksInPath().path == folder)
    #expect(launch.configDir == nil)
    #expect(home.events.last == .exited)
  }

  @Test func theSecondAccountIsReported() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\nexit 0\n", runs: true)
    try home.write("go", "#!/bin/zsh\nCLAUDE_CONFIG_DIR=$HOME/.claude-2 claude\n", runs: true)
    _ = try await home.shell("alias claude2; " + onTerminal + "./go")
    guard case .started(let launch) = home.events.first else { Issue.record("no start"); return }
    #expect(launch.configDir == home.url.path + "/.claude-2")
  }

  @Test(arguments: ["mcp list", "update", "remote-control", "daemon run", "-p hi", "--version", "--settings x.json"])
  func otherUsesAreLeftAlone(words: String) async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\necho \"got:$*\"\n", runs: true)
    let out = try await home.shell(onTerminal + "claude " + words)
    #expect(out.contains("got:" + words))
    #expect(home.events.isEmpty)
  }

  @Test func aKilledClaudeStillCounts() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\nkill -9 $$\n", runs: true)
    _ = try await home.shell(onTerminal + "claude")
    #expect(home.events.last == .exited)
  }

  @Test func aClaudeStoppedWithKillStillCounts() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\nexec sleep 5\n", runs: true)
    try home.write("go", "#!/bin/zsh\nsetopt monitor\nclaude &\nsleep 0.6\nkill %1\nsleep 0.4\n", runs: true)
    _ = try await home.shell(onTerminal + "./go")
    #expect(home.events.count == 2)
    #expect(home.events.last == .exited)
  }

  @Test func twoCopiesInThePathDoNotCallEachOther() async throws {
    let home = try Home()
    try FileManager.default.copyItem(at: home.bin, to: home.url.appending(path: "tools2"))
    try FileManager.default.createDirectory(at: home.url.appending(path: "odd/zsh"), withIntermediateDirectories: true)
    let start = Date()
    let out = try await home.shell("PATH=\"$HOME/tools:$HOME/odd:$HOME/tools2:/bin:/usr/bin\" perl -e 'alarm 3; exec @ARGV' zsh -c 'echo got-through'")
    #expect(out.contains("got-through"))
    #expect(Date().timeIntervalSince(start) < 3)
  }

  @Test func theResumeLineIsNotHandedToPrograms() async throws {
    let home = try Home()
    let out = try await home.shell("echo \"[$STHMUX_RESUME][$(sh -c 'echo $STHMUX_RESUME')]\"", more: ["STHMUX_RESUME": "echo secret"])
    #expect(out.contains("[echo secret][]"))
  }

  @Test func aMissingClaudeSaysSo() async throws {
    let home = try Home()
    let out = try await home.shell("claude 2>&1")
    #expect(out.contains("claude not found"))
  }

  @Test func oldTextIsPrintedOnce() async throws {
    let home = try Home()
    try home.write("old text", "line one\nline two\n")
    let out = try await home.shell("echo end; echo \"[$STHMUX_REPLAY]\"", replay: home.url.appending(path: "old text"))
    #expect(out.contains("line one\nline two"))
    #expect(out.components(separatedBy: "line one").count == 2)
    #expect(out.contains("[]"))
  }

  @Test func hooksArriveInOrder() async throws {
    let home = try Home()
    let names = (1...20).map { "Event\($0)" }
    let calls = names.map { "echo '{\"hook_event_name\":\"\($0)\",\"session_id\":\"s\"}' | \"$STHMUX_BIN/sthmux-hook\" hook" }
    _ = try await home.shell(calls.joined(separator: "\n"))
    #expect(home.events.compactMap { if case .hook(let hook) = $0 { hook.event } else { nil } } == names)
  }

  @Test func brokenMessagesDoNotStopTheLink() async throws {
    let home = try Home()
    let socket = "$STHMUX_SOCKET"
    _ = try await home.shell("echo garbage | nc -U -w 1 \(socket)\nprintf '' | nc -U -w 1 \(socket)\necho 'not json' | \"$STHMUX_BIN/sthmux-hook\" hook\n\"$STHMUX_BIN/sthmux-hook\" exited")
    #expect(home.events == [.exited])
  }

  @Test func readingTheSettingsAgainKeepsSthmuxFirst() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\n", runs: true)
    let out = try await home.shell("source ~/.zshrc\nwhence -p claude\nsource ~/.zshrc\nwhence -p claude")
    #expect(out.components(separatedBy: home.bin.path + "/claude").count == 3)
  }

  @Test func otherUsesOfZshAreLeftAlone() async throws {
    let home = try Home()
    try home.write("script", "#!/usr/bin/env zsh\necho script-$ZDOTDIR-$1-\n", runs: true)
    let out = try await home.shell("zsh -c 'echo plain-$ZDOTDIR-'; zsh -fc 'echo bare-$ZDOTDIR-'; ./script 'a b'; ZDOTDIR=/tmp zsh -c 'echo own-$ZDOTDIR-'; zsh -c 'exit 5'; echo code-$?")
    for part in ["plain--", "bare--", "script--a b-", "own-/tmp-", "code-5"] { #expect(out.contains(part), "\(out)") }
  }

  @Test func anInteractiveInnerShellFindsTheWrapper() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\n", runs: true)
    let out = try await home.shell("exec zsh -il\nwhence -p claude\necho \"[$ZDOTDIR]\"")
    #expect(out.contains(home.bin.path + "/claude"), "\(out)")
    #expect(out.contains("[]"), "\(out)")
  }

  @Test func theWrapperNeverCallsItself() async throws {
    let home = try Home()
    try home.write(".local/bin/claude", "#!/bin/sh\necho real-one\n", runs: true)
    let out = try await home.shell("env -i HOME=$HOME PATH=\"$PATH\" claude hello\nenv -i HOME=$HOME PATH=\"$STHMUX_BIN:/usr/bin:/bin\" claude 2>&1")
    #expect(out.contains("real-one"))
    #expect(out.contains("claude not found"))
  }

  @Test func aSlowTalkerDoesNotHoldUpTheRest() async throws {
    let home = try Home()
    let drip = "perl -MIO::Socket::UNIX -e '$|=1; $s=IO::Socket::UNIX->new($ENV{STHMUX_SOCKET}); for(1..20){ syswrite($s,\"x\"); select(undef,undef,undef,0.3) }' &"
    let start = Date()
    _ = try await home.shell(drip + "\nsleep 0.4\n\"$STHMUX_BIN/sthmux-hook\" exited\nsleep 1.6")
    #expect(home.events == [.exited])
    #expect(Date().timeIntervalSince(start) < 5)
  }

  @Test func aFloodOfJunkLosesNothing() async throws {
    let home = try Home()
    let junk = "perl -MIO::Socket::UNIX -e 'for(1..400){ $s=IO::Socket::UNIX->new($ENV{STHMUX_SOCKET}) or next; syswrite($s, \"{\" x int(rand(9000))) if $_ % 3; close $s }' &"
    let calls = (1...30).map { "echo '{\"hook_event_name\":\"E\($0)\",\"session_id\":\"s\"}' | \"$STHMUX_BIN/sthmux-hook\" hook" }
    _ = try await home.shell(([junk, junk, junk] + calls).joined(separator: "\n") + "\nsleep 0.5")
    #expect(home.events.compactMap { if case .hook(let hook) = $0 { hook.event } else { nil } } == (1...30).map { "E\($0)" })
  }

  @Test func halfAnEmojiDoesNotLoseTheMessage() async throws {
    let home = try Home()
    _ = try await home.shell(#"printf '%s' '{"hook_event_name":"Stop","session_id":"s","tool_response":"cut \ud83d","tool_name":"R"}' | "$STHMUX_BIN/sthmux-hook" hook"#)
    #expect(home.events.count == 1)
  }

  @Test func thePromptStillSeesTheLastResult() async throws {
    let home = try Home()
    try home.write(".zshrc", "after() { echo \"[last $?]\" }\nprecmd_functions+=(after)\n")
    let out = try await home.shell("(exit 3)")
    #expect(out.contains("[last 3]"))
  }

  @Test func theHookSaysWhichActionItIs() async throws {
    let home = try Home()
    let send = { (input: String) in "echo '{\"hook_event_name\":\"E\",\"tool_input\":\(input)}' | \"$STHMUX_BIN/sthmux-hook\" hook" }
    _ = try await home.shell([send(#"{"a":1,"b":"x"}"#), send(#"{"b":"x","a":1}"#), send(#"{"a":2,"b":"x"}"#)].joined(separator: "\n"))
    let inputs = home.events.compactMap { if case .hook(let hook) = $0 { hook.input } else { nil } }
    #expect(inputs.count == 3)
    #expect(inputs[0] == inputs[1])
    #expect(inputs[0] != inputs[2])
  }
}
