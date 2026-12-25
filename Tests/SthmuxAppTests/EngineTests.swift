import AppKit
import Testing
@testable import SthmuxApp

@MainActor private func config(_ text: String) throws -> Config {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try text.write(to: file, atomically: true, encoding: .utf8)
  defer { try? FileManager.default.removeItem(at: file) }
  return Config(file: file.path)
}

@MainActor @Test func engineIsPinned() { #expect(Engine.version.hasPrefix("1.4.0")) }

@MainActor @Test func readsColorsAndNumbers() throws {
  let c = try config("background = #282828\nunfocused-split-opacity = 0.35\nfont-size = 18\nfont-family = \"SF Mono\"\n")
  let color = try #require(c.color("background"))
  #expect(abs(color.redComponent - 40.0 / 255) < 0.001)
  #expect(c.number("unfocused-split-opacity") == 0.35)
  #expect(c.problems.isEmpty)
}

@MainActor @Test func itsOwnFileWinsOverGhosttys() throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let ghostty = folder.appending(path: "ghostty").path, own = folder.appending(path: "own").path
  try "theme = Gruvbox Dark\nbackground-opacity = 0.85\n".write(toFile: ghostty, atomically: true, encoding: .utf8)
  #expect(Config(file: ghostty, own: own).problems.isEmpty)
  try "theme = Ghostty Default Style Dark\n".write(toFile: own, atomically: true, encoding: .utf8)
  let c = Config(file: ghostty, own: own), color = try #require(c.color("background"))
  #expect(abs(color.redComponent - 0x28 / 255.0) < 0.001 && abs(color.blueComponent - 0x34 / 255.0) < 0.001)
  #expect(abs((c.number("background-opacity") ?? 0) - 0.85) < 0.001)
  #expect(c.problems.isEmpty)
  #expect(Config.ownFile == nil)
}

@MainActor @Test func itsOwnLookIsTheDefault() throws {
  let folder = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)"), defaults = project.appending(path: "Resources/sthmux.conf").path
  defer { try? FileManager.default.removeItem(at: folder) }
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let ghostty = folder.appending(path: "ghostty").path, own = folder.appending(path: "new/config").path
  try "theme = Gruvbox Dark\nbackground-opacity = 1\nunfocused-split-opacity = 0.35\n".write(toFile: ghostty, atomically: true, encoding: .utf8)
  let back = { (c: Config) in c.color("background").map { Int(($0.redComponent * 255).rounded()) } }

  let first = Config(file: ghostty, extra: defaults, own: own)
  #expect(back(first) == 0x28 && first.color("background")?.blueComponent != first.color("background")?.redComponent)
  #expect(abs((first.number("background-opacity") ?? 0) - 0.85) < 0.001)
  #expect(first.number("unfocused-split-opacity") == 0.35)
  #expect(first.problems.isEmpty)

  let file = try #require(Config.ready(own, from: defaults))
  #expect(try Data(contentsOf: file) == Data(contentsOf: URL(filePath: defaults)))
  try "theme = Gruvbox Light\n".write(to: file, atomically: true, encoding: .utf8)
  #expect(Config.ready(own, from: defaults) == file)
  #expect(back(Config(file: ghostty, extra: defaults, own: own)) == 0xfb)
}

@MainActor @Test func reportsAMistakeInTheFile() throws {
  #expect(try !config("no-such-key = 1\n").problems.isEmpty)
}

@MainActor @Test func titleDropsLeadingSymbols() {
  #expect(TerminalView.cleanTitle("✳ Add dark mode") == "Add dark mode")
  #expect(TerminalView.cleanTitle("⠂ Add dark mode") == "Add dark mode")
  #expect(TerminalView.cleanTitle("Fix #12") == "Fix #12")
  #expect(TerminalView.cleanTitle("✳") == "")
}

@MainActor @Test func quotesDroppedFiles() {
  #expect(TerminalView.quoted("/a b/it's.txt") == "'/a b/it'\\''s.txt'")
  #expect(TerminalView.quoted("/plain/file.txt") == "/plain/file.txt")
}
