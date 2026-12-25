import AppKit
import GhosttyKit
import UniformTypeIdentifiers

enum Clipboard {
  private static let selection = NSPasteboard(name: NSPasteboard.Name("com.nlanhson.sthmux.selection"))

  private static var caught: ((String) -> Void)?

  static func catching(_ work: () -> Void) -> String? {
    var text: String?
    caught = { text = $0 }
    defer { caught = nil }
    work()
    return text
  }

  private static func board(_ place: ghostty_clipboard_e) -> NSPasteboard {
    place == GHOSTTY_CLIPBOARD_STANDARD ? .general : selection
  }

  private struct Part {
    let mime: String
    let data: Data
    var text: String { String(decoding: data, as: UTF8.self) }
  }

  static func text(on board: NSPasteboard) -> String? {
    if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty {
      return files.map { TerminalView.quoted($0.path) }.joined(separator: " ")
    }
    return board.string(forType: .string)
  }

  private static func data(on board: NSPasteboard, mime: String) -> Data? {
    if mime.hasPrefix("text/plain") { return text(on: board).map { Data($0.utf8) } }
    return UTType(mimeType: mime).flatMap { board.data(forType: .init($0.identifier)) }
  }

  static func read(_ owner: UnsafeMutableRawPointer?, _ place: ghostty_clipboard_e, _ state: UnsafeMutableRawPointer?,
                   _ mimes: UnsafePointer<UnsafePointer<CChar>?>?, _ count: Int, _ list: Bool) -> ghostty_clipboard_read_result_e {
    guard Thread.isMainThread, let surface = TerminalView.from(data: owner)?.surface else { return GHOSTTY_CLIPBOARD_READ_UNSUPPORTED }
    let board = board(place)
    let wanted = (0..<count).compactMap { mimes?[$0].map { String(cString: $0) } }
    let parts = wanted.compactMap { mime in data(on: board, mime: mime).map { Part(mime: mime, data: $0) } }
    if parts.isEmpty && !list { return GHOSTTY_CLIPBOARD_READ_UNAVAILABLE }
    let offered = list ? (board.types ?? []).compactMap { UTType($0.rawValue)?.preferredMIMEType } : []
    finish(surface, parts, offered, state, confirmed: false)
    return GHOSTTY_CLIPBOARD_READ_STARTED
  }

  static func confirm(_ owner: UnsafeMutableRawPointer?, _ request: UnsafePointer<ghostty_clipboard_confirm_s>?,
                      _ state: UnsafeMutableRawPointer?, _ kind: ghostty_clipboard_request_e) {
    guard let view = TerminalView.from(data: owner), let surface = view.surface else { return }
    guard Thread.isMainThread, let request = request?.pointee else { return ghostty_surface_deny_clipboard_request(surface, state) }
    let parts = (0..<request.contents_len).map { part(request.contents[$0]) }
    let offered = (0..<request.available_len).compactMap { request.available[$0].map { String(cString: $0) } }
    let pasting = kind == GHOSTTY_CLIPBOARD_REQUEST_PASTE
    ask(view, pasting ? "Paste this text?" : "Let this terminal read your clipboard?",
        pasting ? "It has more than one line, or hidden characters, and could run commands." : "",
        parts.first { $0.mime == "text/plain" }?.text ?? "", pasting ? "Paste" : "Allow", isPaste: pasting) { yes in
      guard let surface = view.surface else { return }
      if yes {
        finish(surface, parts, offered, state, confirmed: true)
      } else {
        ghostty_surface_deny_clipboard_request(surface, state)
      }
    }
  }

  static func write(_ owner: UnsafeMutableRawPointer?, _ place: ghostty_clipboard_e,
                    _ contents: UnsafePointer<ghostty_clipboard_content_s>?, _ count: Int, _ confirm: Bool) {
    guard let contents, count > 0 else { return }
    let parts = (0..<count).map { part(contents[$0]) }, board = board(place)
    if Thread.isMainThread, let caught { return caught(parts[0].text) }
    let save = {
      board.clearContents()
      for part in parts {
        if part.mime.hasPrefix("text/plain") {
          board.setString(part.text, forType: .string)
        } else if let type = UTType(mimeType: part.mime) {
          board.setData(part.data, forType: .init(type.identifier))
        }
      }
    }
    guard Thread.isMainThread else { return DispatchQueue.main.async(execute: confirm ? {} : save) }
    guard confirm, let view = TerminalView.from(data: owner) else { return save() }
    ask(view, "Let this terminal change your clipboard?", "", parts.first { $0.mime == "text/plain" }?.text ?? "", "Allow", isPaste: false) {
      if $0 { save() }
    }
  }

  private static func part(_ raw: ghostty_clipboard_content_s) -> Part {
    Part(mime: String(cString: raw.mime), data: raw.len > 0 ? Data(bytes: raw.data, count: raw.len) : Data())
  }

  static func ask(_ view: NSView, _ title: String, _ detail: String, _ text: String, _ yes: String, isPaste: Bool,
                  _ answer: @escaping (Bool) -> Void) {
    guard let window = view.window, window.attachedSheet == nil else { return answer(false) }
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = [detail, String(text.prefix(400))].filter { !$0.isEmpty }.joined(separator: "\n\n")
    for title in isPaste ? [yes, "Cancel"] : ["Don't Allow", yes] { alert.addButton(withTitle: title) }
    alert.beginSheetModal(for: window) { answer($0 == (isPaste ? .alertFirstButtonReturn : .alertSecondButtonReturn)) }
  }

  private static func finish(_ surface: ghostty_surface_t, _ parts: [Part], _ offered: [String],
                             _ state: UnsafeMutableRawPointer?, confirmed: Bool) {
    let names = parts.map { strdup($0.mime)! }, list = offered.map { strdup($0)! }
    let bodies = parts.map { part in
      let copy = UnsafeMutablePointer<CChar>.allocate(capacity: max(part.data.count, 1))
      part.data.withUnsafeBytes { if let base = $0.baseAddress { memcpy(copy, base, $0.count) } }
      return copy
    }
    defer {
      (names + list).forEach { free($0) }
      bodies.forEach { $0.deallocate() }
    }
    let contents = parts.indices.map { ghostty_clipboard_content_s(mime: names[$0], data: bodies[$0], len: parts[$0].data.count) }
    let available = list.map { UnsafePointer<CChar>?($0) }
    contents.withUnsafeBufferPointer { contents in
      available.withUnsafeBufferPointer { available in
        var done = ghostty_clipboard_complete_s(
          contents: contents.baseAddress, contents_len: contents.count,
          available: available.baseAddress, available_len: available.count,
          confirmed: confirmed, remember: false)
        ghostty_surface_complete_clipboard_request(surface, &done, state)
      }
    }
  }
}
