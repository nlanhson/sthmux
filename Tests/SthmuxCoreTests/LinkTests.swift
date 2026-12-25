import Foundation
import Testing
@testable import SthmuxCore

private final class Files {
  let url = URL(filePath: "/tmp/sthmux-\(UUID().uuidString.prefix(8)) é")
  init() throws {
    try FileManager.default.createDirectory(at: url.appending(path: "docs/run.app"), withIntermediateDirectories: true)
    for (name, text) in ["docs/plan.md": "# Hi", "Makefile": "all:", "a b.txt": "x", "page.html": "<p>", "shot.png": "\u{0}", "tool": "\u{0}\u{1}", "go.command": "rm"] {
      try text.write(to: url.appending(path: name), atomically: true, encoding: .utf8)
    }
  }
  deinit { try? FileManager.default.removeItem(at: url) }
  func target(_ text: String) -> LinkTarget { LinkTarget(text, folder: url.path) }
  func path(_ name: String) -> String { url.path + "/" + name }
}

@Test func webLinksGoToTheBrowser() throws {
  let f = try Files()
  for text in ["https://a.com/x?y=1#z", "http://localhost:3000", "mailto:a@b.c"] { #expect(f.target(text) == .open(URL(string: text)!)) }
}

@Test func textFilesOpenInTheReader() throws {
  let f = try Files()
  for text in ["docs/plan.md", "./docs/plan.md", f.path("docs/plan.md"), "docs/plan.md:12", "docs/plan.md:12:3", "docs/../docs/plan.md", "docs/plan.md.", "docs/plan.md#L4"] {
    #expect(f.target(text) == .read(f.path("docs/plan.md")), "\(text)")
  }
  #expect(f.target("Makefile") == .read(f.path("Makefile")))
  #expect(f.target("a b.txt") == .read(f.path("a b.txt")))
  #expect(f.target(f.url.appending(path: "a b.txt").absoluteString) == .read(f.path("a b.txt")))
  #expect(f.target("go.command") == .read(f.path("go.command")))
}

@Test func picturesAndPagesOpenInTheirApp() throws {
  let f = try Files()
  for name in ["shot.png", "page.html"] { #expect(f.target(name) == .open(URL(filePath: f.path(name)))) }
}

@Test func programsAndFoldersAreOnlyShownInFinder() throws {
  let f = try Files()
  for name in ["tool", "docs", "docs/run.app"] { #expect(f.target(name) == .reveal(URL(filePath: f.path(name))), "\(name)") }
}

@Test func theRestDoesNothing() throws {
  let f = try Files()
  for text in ["", " ", "nothing.md", "javascript:alert(1)", "file:///no/such", "x:y"] { #expect(f.target(text) == .none, "\(text)") }
  #expect(LinkTarget("~/", folder: "/") == .reveal(URL(filePath: NSHomeDirectory())))
}
