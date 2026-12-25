import Foundation

public struct Launch: Codable, Equatable, Sendable {
  public var arguments: [String]
  public var folder: String
  public var configDir: String?

  public init(arguments: [String], folder: String, configDir: String?) {
    (self.arguments, self.folder, self.configDir) = (arguments, folder, configDir)
  }

  public var resumedID: String? {
    let words = arguments.prefix { $0 != "--" }, names = ["--resume", "-r", "--session-id"]
    for (index, word) in words.enumerated() {
      if let name = names.first(where: { word.hasPrefix($0 + "=") }) { return String(word.dropFirst(name.count + 1)) }
      if names.contains(word), index + 1 < words.count, !words[index + 1].hasPrefix("-") { return words[index + 1] }
    }
    return nil
  }

  private static let plain: Set = ["--dangerously-skip-permissions", "--allow-dangerously-skip-permissions", "--restricted", "--safe-mode", "--bare",
                                   "--strict-mcp-config", "--chrome", "--no-chrome", "--ide", "--brief", "--verbose", "--ax-screen-reader",
                                   "--disable-slash-commands", "--exclude-dynamic-system-prompt-sections"]
  private static let single: Set = ["--model", "--fallback-model", "--effort", "--agent", "--agents", "--permission-mode", "--system-prompt",
                                    "--append-system-prompt", "--system-prompt-file", "--append-system-prompt-file", "--system-prompt-snapshot",
                                    "--setting-sources", "--plugin-dir", "--plugin-url", "--autocompact", "--debug-file"]
  private static let many: Set = ["--add-dir", "--mcp-config", "--tools", "--allowedTools", "--allowed-tools", "--disallowedTools", "--disallowed-tools",
                                  "--betas"]

  public struct Typed: Equatable, Sendable {
    public let input: String
    public let variable: String?
  }

  public static func typed(_ line: String) -> Typed {
    let fits = line.utf8.count <= 900 && !line.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    return fits ? Typed(input: line + "\n", variable: nil) : Typed(input: "eval \"$STHMUX_RESUME\"\n", variable: line)
  }

  public func resumeLine(sessionID: String?) -> String {
    var words = configDir.map { ["CLAUDE_CONFIG_DIR=" + Launch.quoted($0)] } ?? []
    words.append("claude")
    words += kept
    if let sessionID { words += ["--resume", Launch.quoted(sessionID)] }
    return words.joined(separator: " ")
  }

  private var kept: [String] {
    var out: [String] = [], index = 0
    while index < arguments.count {
      let word = arguments[index]
      index += 1
      if word == "--" { break }
      if let equals = word.firstIndex(of: "="), Launch.single.union(Launch.many).contains(String(word[..<equals])) {
        let value = String(word[word.index(after: equals)...])
        out.append(word[...equals] + Launch.quoted(value))
        continue
      }
      if Launch.plain.contains(word) { out.append(word) }
      let isMany = Launch.many.contains(word)
      guard Launch.single.contains(word) || isMany else { continue }
      let values = isMany ? Array(arguments[index...].prefix { !$0.hasPrefix("-") }) : Array(arguments[index...].prefix(1))
      index += values.count
      if !values.isEmpty { out += [word] + values.map(Launch.quoted) }
    }
    return out
  }

  static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
