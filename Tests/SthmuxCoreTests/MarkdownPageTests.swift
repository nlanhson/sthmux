import Foundation
import Testing
@testable import SthmuxCore

private func one(_ text: String) -> String {
  let blocks = MarkdownPage.blocks(text)
  #expect(blocks.count == 1)
  return blocks.first ?? ""
}

@Test func eachPartIsOneBlock() {
  let blocks = MarkdownPage.blocks("# Plan\n\nSome *text*\n\n- [x] a\n- [ ] b\n\n| a | b |\n|---|--:|\n| 1 | 2 |\n\n```swift\nlet x: Array<String>\n```\n")
  #expect(blocks.count == 5)
  #expect(blocks[0] == "<h1>Plan</h1>\n")
  #expect(blocks[1] == "<p>Some <em>text</em></p>\n")
  #expect(blocks[2].contains("type=\"checkbox\" checked=\"\""))
  #expect(!blocks[2].contains("<p>"))
  #expect(blocks[3].contains("<th align=\"right\">b</th>"))
  #expect(blocks[4].contains("let x: Array&lt;String&gt;"))
}

@Test func signsInTextStayVisible() {
  #expect(one("a `Set<Int>` & b < c") == "<p>a <code>Set&lt;Int&gt;</code> &amp; b &lt; c</p>\n")
  #expect(one("## Use `x` now").contains("<code>x</code>"))
}

@Test func scriptsAndFramesAreShownAsText() {
  #expect(!one("<script>alert(1)</script>").contains("<script"))
  #expect(!one("a <iframe src=x></iframe>").contains("<iframe"))
  #expect(!one("<style>p { display: none }</style>").contains("<style"))
  #expect(one("a<br>b").contains("<br>"))
}

@Test func theTopPartOfNotesIsNotAHeading() {
  let blocks = MarkdownPage.blocks("---\nname: a<b\ntype: user\n---\n\n# Hi\n")
  #expect(blocks == ["<pre class=\"top\">name: a&lt;b\ntype: user</pre>\n", "<h1>Hi</h1>\n"])
  #expect(MarkdownPage.blocks("---\n\nno end").first == "<hr />\n")
}

@Test func emptyAndOddText() {
  #expect(MarkdownPage.blocks("").isEmpty)
  #expect(one("é 🌙 日本") == "<p>é 🌙 日本</p>\n")
  #expect(one("a\r\nb\u{0}c").hasPrefix("<p>a\nb"))
}

@Test func plainTextKeepsItsShape() {
  let blocks = MarkdownPage.plain("a <b>\n  c\n\n\nd\n")
  #expect(blocks == ["<pre>a &lt;b&gt;\n  c\n\n\n</pre>\n", "<pre>d\n</pre>\n"])
  #expect(MarkdownPage.plain("").isEmpty)
}

@Test func onlyNewPartsAreMarked() {
  let old = ["a", "b", "c"]
  #expect(matches(from: old, to: old) == [0, 1, 2])
  #expect(matches(from: old, to: ["a", "x", "b", "c"]) == [0, nil, 1, 2])
  #expect(matches(from: old, to: ["a", "B", "c"]) == [0, nil, 2])
  #expect(matches(from: old, to: ["c"]) == [2])
  #expect(matches(from: [], to: ["a"]) == [nil])
  #expect(matches(from: ["a", "a"], to: ["a", "a", "a"]).compactMap { $0 } == [0, 1])
}

@Test func aTotalRewriteOfABigFileIsQuick() {
  let old = (0..<50_000).map { "old \($0)" }, new = (0..<50_000).map { "new \($0)" }
  let start = Date()
  #expect(matches(from: old, to: new).allSatisfy { $0 == nil })
  #expect(matches(from: [], to: new).allSatisfy { $0 == nil })
  #expect(matches(from: ["x"], to: new).allSatisfy { $0 == nil })
  #expect(Date().timeIntervalSince(start) < 1)
}

@Test func veryLongWordsCanBreak() {
  let word = String(repeating: "a", count: 5_000), short = String(repeating: "word ", count: 5_000)
  #expect(MarkdownPage.plain(word)[0].components(separatedBy: "<wbr>").count == 3)
  #expect(MarkdownPage.blocks(word)[0].components(separatedBy: "<wbr>").count == 3)
  #expect(MarkdownPage.plain(word)[0].replacingOccurrences(of: "<wbr>", with: "") == "<pre>\(word)\n</pre>\n")
  #expect(!MarkdownPage.plain(short)[0].contains("<wbr>"))
  let odd = String(repeating: "&é🌙<", count: 2_000), page = MarkdownPage.plain(odd)[0]
  #expect(page.replacingOccurrences(of: "<wbr>", with: "") == "<pre>" + String(repeating: "&amp;é🌙&lt;", count: 2_000) + "\n</pre>\n")
  let link = "[x](http://e.com/" + word + ")"
  #expect(!MarkdownPage.blocks(link)[0].contains("<wbr>"))
}

private func matches(from old: [String], to new: [String]) -> [Int?] {
  let change = MarkdownPage.change(from: old, to: new)
  #expect(zip(change.kept, change.blocks).allSatisfy { ($0 < 0) != $1.isEmpty })
  return Array(0..<change.start) + change.kept.map { $0 < 0 ? nil : $0 } + (0..<change.end).map { old.count - change.end + $0 }
}
