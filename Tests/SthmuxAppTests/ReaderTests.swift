import AppKit
import SthmuxCore
import Testing
import WebKit
@testable import SthmuxApp

extension WindowTests {
@MainActor
@Suite(.serialized)
final class ReaderTests {
  let folder = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)")
  var file: URL { folder.appending(path: "PLAN.md") }
  let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
  var changes = 0

  init() throws {
    Bench.started
    window.isReleasedWhenClosed = false
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  private func write(_ text: String) throws { try Data(text.utf8).write(to: file) }

  private func reader(_ url: URL? = nil) -> ReaderView {
    let view = ReaderView(item: ItemID(), path: (url ?? file).path)
    view.onChange = { [weak self] in self?.changes += 1 }
    view.frame = window.contentView!.bounds
    window.contentView!.addSubview(view)
    return view
  }

  private func ask(_ view: ReaderView, _ script: String) async -> String {
    let value = try? await view.web.callAsyncJavaScript("return String(\(script))", arguments: [:], in: nil, contentWorld: .defaultClient)
    return value as? String ?? "nothing"
  }

  private func wait(_ view: ReaderView, _ script: String, _ wanted: String) async -> String {
    var last = ""
    for _ in 0..<60 {
      last = await ask(view, script)
      if last == wanted { break }
      await Bench.settle(0.05)
    }
    return last
  }

  private let words = "document.body.innerText.replace(/\\s+/g, ' ').trim()"

  @Test func showsTheFileAndFollowsChanges() async throws {
    try write("# Plan\n\nfirst\n")
    let view = reader()
    #expect(await wait(view, words, "Plan first") == "Plan first")
    #expect(await ask(view, "document.querySelectorAll('.new').length") == "0")
    #expect(changes == 0)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data("\nsecond\n".utf8))
    try handle.close()
    #expect(await wait(view, words, "Plan first second") == "Plan first second")
    #expect(await ask(view, "[...document.querySelectorAll('.new')].map(n => n.innerText.trim())") == "second")
    #expect(changes == 1)
    try "# Plan\n\nswapped\n".write(to: file, atomically: true, encoding: .utf8)
    #expect(await wait(view, words, "Plan swapped") == "Plan swapped")
    try "# Plan\n\nagain\n".write(to: file, atomically: true, encoding: .utf8)
    #expect(await wait(view, words, "Plan again") == "Plan again")
    #expect(changes == 3)
  }

  @Test func aFileThatGoesAwayCanComeBack() async throws {
    try write("here")
    let view = reader()
    #expect(await wait(view, words, "here") == "here")
    try FileManager.default.removeItem(at: file)
    for _ in 0..<40 where !view.isGone { await Bench.settle(0.05) }
    #expect(view.isGone)
    try write("back")
    #expect(await wait(view, words, "back") == "back")
    #expect(!view.isGone)
  }

  @Test func keepsYourPlace() async throws {
    let parts = (1...80).map { "part \($0)" }
    try write(parts.joined(separator: "\n\n"))
    let view = reader()
    _ = await wait(view, "document.getElementById('page').children.length", "80")
    let spot = "Math.round(document.getElementById('page').children[INDEX].getBoundingClientRect().top)"
    _ = await ask(view, "(document.getElementById('page').children[40].scrollIntoView(), 1)")
    let before = await ask(view, spot.replacingOccurrences(of: "INDEX", with: "40"))
    try write((["new one", "new two"] + parts).joined(separator: "\n\n"))
    _ = await wait(view, "document.getElementById('page').children.length", "82")
    #expect(await ask(view, spot.replacingOccurrences(of: "INDEX", with: "42")) == before)
  }

  @Test func scriptsInTheFileDoNothing() async throws {
    try write("a <img src=x onerror=\"document.title='bad'\"> <script>document.title='bad'</script>\n\n[x](javascript:document.title='bad')")
    let view = reader()
    _ = await wait(view, "document.getElementById('page').children.length", "2")
    await Bench.settle(0.3)
    #expect(await ask(view, "document.title") != "bad")
  }

  @Test func picturesNextToTheFileShow() async throws {
    let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 7, pixelsHigh: 5, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    try picture.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "a b.png"))
    try Data("secret".utf8).write(to: folder.appending(path: "notes.txt"))
    try write("![](a%20b.png) ![](notes.txt) ![](https://example.com/x.png)")
    let view = reader()
    let widths = "[...document.images].map(i => i.naturalWidth)"
    #expect(await wait(view, widths, "7,0,0") == "7,0,0")
  }

  @Test func otherFilesShowAsPlainText() async throws {
    let other = folder.appending(path: "x.swift")
    try Data("# not a title\nlet a: Set<Int>".utf8).write(to: other)
    let view = reader(other)
    #expect(await wait(view, "document.querySelector('pre')?.innerText.trim()", "# not a title\nlet a: Set<Int>") == "# not a title\nlet a: Set<Int>")
    #expect(await ask(view, "document.querySelectorAll('h1').length") == "0")
  }

  @Test func aHugeFileIsCut() async throws {
    try write(String(repeating: "word word word word\n\n", count: 300_000))
    let view = reader()
    #expect(view.isCut)
    let start = Date()
    #expect(await wait(view, "document.querySelectorAll('.note').length", "1") == "1")
    #expect(Date().timeIntervalSince(start) < 3)
  }

  @Test func aClosedReaderGoesAway() async throws {
    try write("here")
    weak var old: ReaderView?
    try await {
      let view = reader()
      old = view
      _ = await wait(view, words, "here")
      view.removeFromSuperview()
    }()
    for _ in 0..<40 where old != nil { await Bench.settle(0.05) }
    #expect(old == nil)
  }

  @Test func linksToAPartWork() async throws {
    try write("[a](#the-last-part) [b](other.md#x)\n\n" + String(repeating: "line\n\n", count: 200) + "## The last `part`!\n\nend")
    let view = reader()
    var links: [String] = []
    view.onLink = { links.append($0) }
    _ = await wait(view, "document.links.length", "2")
    _ = await ask(view, "(document.links[1].click(), 1)")
    _ = await ask(view, "(document.links[0].click(), 1)")
    #expect(await wait(view, "scrollY > 1000", "true") == "true")
    #expect(links == [folder.path + "/other.md"])
  }

  @Test func linksAreHandedOver() async throws {
    try write("[a](other.md) [b](https://example.com/)")
    let view = reader()
    var links: [String] = []
    view.onLink = { links.append($0) }
    _ = await wait(view, "document.links.length", "2")
    for index in 0..<2 { _ = await ask(view, "(document.links[\(index)].click(), 1)") }
    await Bench.settle(0.3)
    #expect(links == [folder.path + "/other.md", "https://example.com/"])
    #expect(await ask(view, "document.links.length") == "2")
  }

  @Test(.timeLimit(.minutes(1)), arguments: ["pipe", "folder", "loop", "locked"])
  func oddFilesCountAsGone(kind: String) async throws {
    switch kind {
    case "pipe": mkfifo(file.path, 0o600)
    case "folder": try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
    case "loop": symlink(file.path, file.path)
    default:
      try write("secret")
      chmod(file.path, 0)
    }
    let view = reader()
    #expect(view.isGone)
    try? FileManager.default.removeItem(at: file)
    try write("back again")
    #expect(await wait(view, words, "back again") == "back again")
  }

  @Test func thePageHasItsWidthFromTheStart() throws {
    try write("hello")
    let view = ReaderView(item: ItemID(), path: file.path)
    view.frame = NSRect(x: 0, y: 0, width: 420, height: 200)
    #expect(view.web.frame.width == 420)
  }

  @Test(arguments: ["log", "md"])
  func aBigGrowingFileLeavesTheAppFree(kind: String) async throws {
    let big = folder.appending(path: "big." + kind), line = "2026-12-24 12:00:00 a line of a log with some words in it\n"
    try Data(String(repeating: String(repeating: line, count: 10) + "\n", count: 5_000).utf8).write(to: big)
    let view = reader(big)
    _ = await wait(view, "document.body.innerText.length > 1000", "true")
    let pen = try FileHandle(forWritingTo: big), start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try pen.seekToEnd()
    for step in 0..<50 {
      try pen.write(contentsOf: Data("step \(step)\n\n".utf8))
      await Bench.settle(0.03)
    }
    let busy = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
    #expect(busy < 0.5)
    #expect(await wait(view, "document.body.innerText.includes('step 49')", "true") == "true")
  }

  @Test func aFileThatNeverRestsStillShowsUp() async throws {
    try write("start")
    let view = reader()
    _ = await wait(view, "document.body.innerText.includes('start')", "true")
    let pen = try FileHandle(forWritingTo: file)
    try pen.seekToEnd()
    var seen = false
    for step in 0..<60 {
      try pen.write(contentsOf: Data("\n\nline \(step)".utf8))
      await Bench.settle(0.02)
      if step % 10 == 9 { seen = await ask(view, "document.body.innerText.includes('line 3')") == "true" }
      if seen { break }
    }
    #expect(seen)
  }
}
}
