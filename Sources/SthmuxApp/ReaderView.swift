import AppKit
import SthmuxCore
import UniformTypeIdentifiers
import WebKit

final class ReaderView: NSView, WKNavigationDelegate {
  private static let scheme = "sthmux-file", limit = 5_000_000
  let item: ItemID
  let path: String
  var onChange: (() -> Void)?
  var onFocus: (() -> Void)? { didSet { web.onFocus = onFocus } }
  var onKey: ((NSEvent) -> Bool)?
  var onLink: ((String) -> Void)?
  var onCount: ((Int?, Int?) -> Void)?
  var theme = Theme(Engine.shared.config) { didSet { paint() } }
  private(set) var isGone = false { didSet { note.isHidden = !isGone } }
  private(set) var isCut = false
  private var willReload = false, isReading = false, wantsMore = false, hasRead = false
  private var pause = 0.05
  private static let queue = DispatchQueue(label: "sthmux.reader", qos: .userInitiated, attributes: .concurrent)
  private(set) lazy var web = makePage()
  private let note = NSTextField(labelWithString: "File is gone")
  private var text: String?
  private var blocks: [String] = []
  private var shown: [String]?
  private var isReady = false
  private var watch: DispatchSourceFileSystemObject?
  private var retry: DispatchWorkItem?

  private var url: URL { URL(filePath: path) }
  private var isMarkdown: Bool { ["md", "markdown", "mdx", "mdown"].contains(url.pathExtension.lowercased()) }

  init(item: ItemID, path: String) {
    (self.item, self.path) = (item, path)
    super.init(frame: .zero)
    note.isHidden = true
    note.alignment = .center
    addSubview(web)
    addSubview(note)
    paint()
    reload()
    openPage()
  }

  required init?(coder: NSCoder) { fatalError() }
  deinit {
    watch?.cancel()
    retry?.cancel()
  }

  override var isFlipped: Bool { true }

  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    web.frame = bounds
    note.frame = NSRect(x: 0, y: (bounds.height / 2 - 10).rounded(), width: bounds.width, height: 20)
  }

  override func draw(_ dirty: NSRect) {
    theme.back.setFill()
    bounds.fill(using: .copy)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if let current = window?.firstResponder as? NSView, current.isDescendant(of: self), onKey?(event) == true { return true }
    return super.performKeyEquivalent(with: event)
  }

  /* File */

  private enum Found { case gone, same, new(text: String, blocks: [String], isCut: Bool) }

  private func reload() {
    retry?.cancel()
    willReload = false
    guard !isReading else {
      wantsMore = true
      return
    }
    watchFile()
    let old = isGone ? nil : text, (path, isMarkdown) = (path, isMarkdown)
    guard hasRead else { return take(Self.read(path, isMarkdown, unless: nil)) }
    isReading = true
    Self.queue.async { [weak self] in
      let start = DispatchTime.now(), found = Self.read(path, isMarkdown, unless: old)
      let cost = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9
      DispatchQueue.main.async {
        guard let self else { return }
        self.isReading = false
        self.pause = min(max(0.05, cost * 3), 2)
        self.take(found)
        if self.wantsMore { self.reloadSoon() }
        self.wantsMore = false
      }
    }
  }

  private func take(_ found: Found) {
    defer { hasRead = true }
    if watch == nil { again(after: 1) }
    switch found {
    case .gone:
      if !isGone {
        isGone = true
        blocks = []
        show()
      }
      again(after: 1)
    case .same: break
    case .new(let text, let blocks, let isCut):
      let isFirst = self.text == nil
      (self.text, self.blocks, self.isCut, isGone) = (text, blocks, isCut, false)
      show()
      if !isFirst { onChange?() }
    }
  }

  private static func read(_ path: String, _ isMarkdown: Bool, unless old: String?) -> Found {
    guard let data = contents(path) else { return .gone }
    let text = String(decoding: data.prefix(limit), as: UTF8.self), isCut = data.count > limit
    guard text != old else { return .same }
    let note = isCut ? ["<p class=\"note\">This file is very long. Only the first part is shown.</p>\n"] : []
    return .new(text: text, blocks: (isMarkdown ? MarkdownPage.blocks(text) : MarkdownPage.plain(text)) + note, isCut: isCut)
  }

  private static func contents(_ path: String) -> Data? {
    let file = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
    guard file >= 0 else { return nil }
    let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
    var info = stat()
    guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
    return (try? handle.read(upToCount: limit + 1)) ?? Data()
  }

  private func reloadSoon() {
    guard !willReload else { return }
    willReload = true
    again(after: pause)
  }

  private func again(after delay: Double) {
    let work = DispatchWorkItem { [weak self] in self?.reload() }
    retry?.cancel()
    retry = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
  }

  private func watchFile() {
    watch?.cancel()
    watch = nil
    let file = open(path, O_EVTONLY | O_NONBLOCK | O_CLOEXEC)
    guard file >= 0 else { return }
    let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .extend, .delete, .rename], queue: .main)
    source.setEventHandler { [weak self] in self?.reloadSoon() }
    source.setCancelHandler { close(file) }
    source.resume()
    watch = source
  }

  /* Page */

  private func makePage() -> PageView {
    let setup = WKWebViewConfiguration()
    setup.setURLSchemeHandler(Pictures(), forURLScheme: Self.scheme)
    setup.websiteDataStore = .nonPersistent()
    setup.defaultWebpagePreferences.allowsContentJavaScript = false
    let page = PageView(frame: .zero, configuration: setup)
    page.setValue(false, forKey: "drawsBackground")
    page.navigationDelegate = self
    page.unregisterDraggedTypes()
    return page
  }

  private func openPage() {
    isReady = false
    var base = URLComponents()
    (base.scheme, base.host, base.path) = (Self.scheme, "local", url.deletingLastPathComponent().path + "/")
    web.loadHTMLString("""
      <!doctype html><meta charset="utf-8">
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(Self.scheme): data:; style-src 'unsafe-inline'">
      <style>\(css)</style><main id="page"></main>
      """, baseURL: base.url)
  }

  private func paint() {
    note.textColor = theme.soft
    needsDisplay = true
    if isReady { run("document.querySelector('style').textContent = css", ["css": css]) }
  }

  private func show() {
    guard isReady else { return }
    let change = MarkdownPage.change(from: shown ?? [], to: blocks)
    run(Self.update, ["start": change.start, "end": change.end, "kept": change.kept, "blocks": change.blocks, "mark": shown != nil])
    shown = blocks
  }

  private func run(_ script: String, _ values: [String: Any]) {
    web.callAsyncJavaScript(script, arguments: values, in: nil, in: .defaultClient, completionHandler: nil)
  }

  private static let update = """
    const page = document.getElementById('page'), old = [...page.children];
    const from = old.findIndex(n => n.getBoundingClientRect().bottom > 0);
    const tops = old.map(n => n.getBoundingClientRect().top);
    const fresh = kept.map((index, i) => {
      if (index >= 0) return old[index];
      const node = document.createElement('div');
      node.innerHTML = blocks[i];
      if (mark) node.className = 'new';
      return node;
    });
    const next = [...old.slice(0, start), ...fresh, ...old.slice(old.length - end)];
    const stay = new Set(next);
    old.forEach(n => stay.has(n) || n.remove());
    let spot = page.firstChild;
    for (const node of next) {
      if (node === spot) spot = spot.nextSibling; else page.insertBefore(node, spot);
    }
    if (from >= 0 && window.scrollY > 0) {
      let anchor = old.findIndex((n, i) => i >= from && stay.has(n));
      if (anchor < 0) anchor = old.findLastIndex(n => stay.has(n));
      if (anchor >= 0) window.scrollBy(0, old[anchor].getBoundingClientRect().top - tops[anchor]);
    }
    """

  /* Find */

  func find(_ text: String, step: Int?) {
    web.callAsyncJavaScript(Self.search, arguments: ["text": text, "step": step.map { $0 as Any } ?? NSNull()], in: nil, in: .defaultClient) { [weak self] result in
      guard let pair = try? result.get() as? [Int] else { return }
      self?.onCount?(pair[1] == 0 ? nil : pair[0], text.isEmpty ? nil : pair[1])
    }
  }

  func selection(_ done: @escaping (String) -> Void) {
    web.callAsyncJavaScript("return String(getSelection())", arguments: [:], in: nil, in: .defaultClient) { done((try? $0.get() as? String) ?? "") }
  }

  private static let search = """
    CSS.highlights.delete('found');
    CSS.highlights.delete('now');
    if (!text) { globalThis.spot = null; return [0, 0]; }
    const walk = document.createTreeWalker(document.getElementById('page'), NodeFilter.SHOW_TEXT), nodes = [], starts = [];
    let all = '';
    while (walk.nextNode()) { nodes.push(walk.currentNode); starts.push(all.length); all += walk.currentNode.data; }
    const low = all.toLowerCase(), same = low.length === all.length, body = same ? low : all, word = same ? text.toLowerCase() : text;
    const found = [];
    let node = 0;
    const place = at => { while (node + 1 < nodes.length && starts[node + 1] <= at) node++; return [nodes[node], at - starts[node]]; };
    for (let at = body.indexOf(word); at >= 0 && found.length < 5000; at = body.indexOf(word, at + word.length)) {
      const range = new Range();
      range.setStart(...place(at));
      const [last, end] = place(at + word.length - 1);
      range.setEnd(last, end + 1);
      found.push(range);
    }
    if (!found.length) { globalThis.spot = null; return [0, 0]; }
    let now = globalThis.spot;
    if (step === null || now == null) now = Math.max(0, found.findIndex(r => r.getBoundingClientRect().bottom > 0));
    else now = (Math.min(now, found.length - 1) + step + found.length) % found.length;
    globalThis.spot = now;
    CSS.highlights.set('found', new Highlight(...found));
    const one = new Highlight(found[now]);
    one.priority = 1;
    CSS.highlights.set('now', one);
    const box = found[now].getBoundingClientRect();
    if (step !== 0 && (box.top < 50 || box.bottom > innerHeight - 20)) scrollBy(0, box.top - innerHeight / 3);
    return [now, found.length];
    """

  private var css: String {
    let color = { (color: NSColor) -> String in
      let c = color.usingColorSpace(.sRGB) ?? .gray
      return "rgba(\(Int((c.redComponent * 255).rounded())), \(Int((c.greenComponent * 255).rounded())), \(Int((c.blueComponent * 255).rounded())), \(c.alphaComponent))"
    }
    let font = Engine.shared.config.text("font-family").map { "'\($0.filter { $0 != "'" && $0 != "\\" && $0 != "<" })', " } ?? ""
    return """
      :root { color-scheme: \(theme.isDark ? "dark" : "light"); }
      body { margin: 0; padding: 14px 20px 40px; font: 15px/1.6 -apple-system, sans-serif; color: \(color(theme.front)); overflow-wrap: break-word; }
      main { max-width: 760px; margin: 0 auto; }
      h1, h2, h3, h4, h5, h6 { line-height: 1.3; margin: 1.4em 0 .5em; }
      h1 { font-size: 22px; } h2 { font-size: 18px; } h3 { font-size: 16px; } h4, h5, h6 { font-size: 15px; }
      main > div:first-child > :first-child { margin-top: 0; }
      p, ul, ol, table, blockquote, pre { margin: 0 0 .8em; }
      ul, ol { padding-left: 1.5em; } li { margin: .2em 0; } li > ul, li > ol, li > p { margin-bottom: .2em; }
      li:has(> input[type=checkbox]) { list-style: none; margin-left: -1.4em; } li > input { margin: 0 .35em 0 0; }
      a { color: \(color(Theme.blue)); text-decoration: none; } a:hover { text-decoration: underline; }
      code, pre { font: 13px/1.5 \(font)ui-monospace, Menlo, monospace; }
      code { background: \(color(theme.row)); border-radius: 4px; padding: .1em .35em; }
      pre { background: \(color(theme.row)); border-radius: 6px; padding: 10px 12px; overflow-x: auto; } pre code { background: none; padding: 0; }
      pre.top, .note { color: \(color(theme.soft)); }
      table { border-collapse: collapse; display: block; overflow-x: auto; } th, td { border: 1px solid \(color(theme.line)); padding: 5px 10px; }
      blockquote { border-left: 3px solid \(color(theme.line)); padding-left: 12px; margin-left: 0; color: \(color(theme.soft)); }
      hr { border: 0; border-top: 1px solid \(color(theme.line)); margin: 1.4em 0; } img { max-width: 100%; }
      @keyframes fade { from { background: \(color(Theme.blue.withAlphaComponent(0.35))); } }
      ::highlight(found) { background: \(color(theme.found)); color: \(color(theme.foundText)); }
      ::highlight(now) { background: \(color(theme.now)); color: \(color(theme.nowText)); }
      .new { animation: fade 3s ease-out; border-radius: 4px; }
      """ + (isMarkdown ? "" : "\nmain { max-width: none; } pre { background: none; padding: 0; margin: 0; white-space: pre-wrap; }")
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    isReady = true
    shown = nil
    show()
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { openPage() }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    if action.navigationType == .other, !isReady { return decisionHandler(.allow) }
    decisionHandler(.cancel)
    guard action.navigationType == .linkActivated, let url = action.request.url else { return }
    if url.scheme != Self.scheme {
      onLink?(url.absoluteString)
    } else if let part = url.fragment(percentEncoded: false), url.path == self.url.deletingLastPathComponent().path {
      run(Self.jump, ["part": part])
    } else {
      onLink?(url.path)
    }
  }

  private static let jump = """
    const slug = text => text.toLowerCase().trim().replace(/[^\\p{L}\\p{N}\\s_-]/gu, '').replace(/\\s/g, '-');
    const titles = [...document.querySelectorAll('h1, h2, h3, h4, h5, h6')];
    (document.getElementById(part) ?? titles.find(n => slug(n.textContent) === part.toLowerCase()))?.scrollIntoView();
    """
}

private final class Pictures: NSObject, WKURLSchemeHandler {
  func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
    guard let url = task.request.url, let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
          let data = try? Data(contentsOf: URL(filePath: url.path)) else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
    task.didReceive(URLResponse(url: url, mimeType: type.preferredMIMEType, expectedContentLength: data.count, textEncodingName: nil))
    task.didReceive(data)
    task.didFinish()
  }

  func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}

final class PageView: WKWebView {
  var onFocus: (() -> Void)?

  override func becomeFirstResponder() -> Bool {
    let done = super.becomeFirstResponder()
    if done { onFocus?() }
    return done
  }

  override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
    let keep = ["Copy", "CopyLink", "LookUp", "SearchWeb", "Share", "Translate", "Speech"].map { "WKMenuItemIdentifier" + $0 }
    menu.items.removeAll { !$0.isSeparatorItem && !keep.contains($0.identifier?.rawValue ?? "") }
    super.willOpenMenu(menu, with: event)
  }
}
