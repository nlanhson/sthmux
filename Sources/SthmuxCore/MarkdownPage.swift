import Foundation
import cmark_gfm
import cmark_gfm_extensions

public enum MarkdownPage {
  private static let ready: Void = cmark_gfm_core_extensions_ensure_registered()

  public static func blocks(_ text: String) -> [String] {
    let (top, body) = split(text)
    return (top.map { ["<pre class=\"top\">\(escape($0))</pre>\n"] } ?? []) + render(body)
  }

  public static func plain(_ text: String) -> [String] {
    var blocks: [String] = [], lines: [Substring] = []
    let flush = {
      if !lines.isEmpty { blocks.append(breakable("<pre>\(escape(lines.joined(separator: "\n")))\n</pre>\n")) }
      lines = []
    }
    for line in text.split(separator: "\n", omittingEmptySubsequences: false).dropLast(text.hasSuffix("\n") || text.isEmpty ? 1 : 0) {
      if lines.last?.isEmpty == true, !line.isEmpty { flush() }
      lines.append(line)
    }
    flush()
    return blocks
  }

  public struct Change: Equatable, Sendable {
    public let start, end: Int
    public let kept: [Int]
    public let blocks: [String]
  }

  public static func change(from old: [String], to new: [String]) -> Change {
    var start = 0, end = 0
    let most = min(old.count, new.count)
    while start < most, old[start] == new[start] { start += 1 }
    while end < most - start, old[old.count - 1 - end] == new[new.count - 1 - end] { end += 1 }
    let middle = old[start..<(old.count - end)], fresh = new[start..<(new.count - end)]
    var found = [Int?](repeating: nil, count: fresh.count)
    if !middle.isEmpty, !fresh.isEmpty, middle.count + fresh.count < 4_000 {
      var gone: Set<Int> = [], added: Set<Int> = []
      for change in Array(fresh).difference(from: Array(middle)) {
        switch change {
        case .remove(let offset, _, _): gone.insert(offset)
        case .insert(let offset, _, _): added.insert(offset)
        }
      }
      let left = (0..<middle.count).filter { !gone.contains($0) }, right = (0..<fresh.count).filter { !added.contains($0) }
      for (from, to) in zip(left, right) {
        found[to] = from + start
      }
    }
    return Change(start: start, end: end, kept: found.map { $0 ?? -1 }, blocks: zip(found, fresh).map { $0 == nil ? $1 : "" })
  }

  private static func split(_ text: String) -> (top: String?, body: String) {
    guard text.hasPrefix("---\n"), let end = text.range(of: "\n---\n", range: text.index(text.startIndex, offsetBy: 3)..<text.endIndex) else {
      return (nil, text)
    }
    let start = text.index(text.startIndex, offsetBy: 4)
    guard start <= end.lowerBound, text[start...].first != "\n" else { return (nil, text) }
    return (String(text[start..<end.lowerBound]), String(text[end.upperBound...]))
  }

  private static func breakable(_ html: String) -> String {
    let most = 2_000, stops: Set<UInt8> = [9, 10, 13, 32, 60, 62]
    var run = 0, longest = 0
    for byte in html.utf8 {
      run = stops.contains(byte) ? 0 : run + 1
      longest = max(longest, run)
    }
    guard longest > most else { return html }
    var out: [UInt8] = [], isTag = false, isName = false
    run = 0
    for byte in html.utf8 {
      let isStart = byte & 0xC0 != 0x80
      if byte == 60 { isTag = true }
      if !isTag, !isName, isStart, run >= most, !stops.contains(byte) {
        out += Array("<wbr>".utf8)
        run = 0
      }
      out.append(byte)
      if byte == 38 { isName = true } else if byte == 59 { isName = false }
      run = isTag || stops.contains(byte) ? 0 : run + (isStart ? 1 : 0)
      if byte == 62 { isTag = false }
    }
    return String(decoding: out, as: UTF8.self)
  }

  private static func escape(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
  }

  private static func render(_ text: String) -> [String] {
    _ = ready
    guard let parser = cmark_parser_new(CMARK_OPT_DEFAULT) else { return [] }
    defer { cmark_parser_free(parser) }
    for name in ["table", "strikethrough", "tasklist", "autolink", "tagfilter"] {
      if let one = cmark_find_syntax_extension(name) { cmark_parser_attach_syntax_extension(parser, one) }
    }
    var text = text
    text.withUTF8 { bytes in
      bytes.withMemoryRebound(to: CChar.self) { cmark_parser_feed(parser, $0.baseAddress, $0.count) }
    }
    guard let page = cmark_parser_finish(parser) else { return [] }
    defer { cmark_node_free(page) }
    var blocks: [String] = [], node = cmark_node_first_child(page)
    while let current = node {
      if let html = cmark_render_html(current, CMARK_OPT_UNSAFE, cmark_parser_get_syntax_extensions(parser)) {
        blocks.append(breakable(String(cString: html)))
        free(html)
      }
      node = cmark_node_next(current)
    }
    return blocks
  }
}
