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
