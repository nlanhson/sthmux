import Foundation
import SthmuxCore

final class ClaudeLink {
  private let bin, shell: URL
  private let ghostty: URL?
  private let path: String
  private let queue = DispatchQueue(label: "sthmux.link")
  private var source: DispatchSourceRead?
  private let onEvent: (ItemID, ClaudeEvent) -> Void

  init(bin: URL, shell: URL, ghostty: URL? = nil, folder: URL, onEvent: @escaping (ItemID, ClaudeEvent) -> Void) {
    (self.bin, self.shell, self.ghostty, self.onEvent) = (bin, shell, ghostty, onEvent)
    ClaudeLink.removeOld(in: folder)
    let name = "\(getpid())-\(UInt32.random(in: 0..<1_000)).sock", best = folder.appending(path: name).path
    path = best.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path) ? best : NSTemporaryDirectory() + "sthmux-" + name
    listen()
  }

  deinit { close() }

  func close() {
    guard let source else { return }
    unlink(path)
    source.cancel()
    self.source = nil
  }

  private static func removeOld(in folder: URL) {
    for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where file.pathExtension == "sock" {
      guard let pid = file.lastPathComponent.split(separator: "-").first.flatMap({ pid_t($0) }), kill(pid, 0) != 0, errno == ESRCH else { continue }
      try? FileManager.default.removeItem(at: file)
    }
  }

  func environment(for item: ItemID, replay: URL?) -> [String: String] {
    var values = ["STHMUX_SOCKET": path, "STHMUX_TAB": item.uuidString, "STHMUX_BIN": bin.path, "ZDOTDIR": shell.path]
    if let zsh = ghostty?.appending(path: "shell-integration/zsh"), FileManager.default.fileExists(atPath: zsh.path) {
      (values["ZDOTDIR"], values["GHOSTTY_ZSH_ZDOTDIR"]) = (zsh.path, shell.path)
    }
    values["STHMUX_REPLAY"] = replay?.path
    return values
  }

  private func listen() {
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let file = socket(AF_UNIX, SOCK_STREAM, 0)
    let bound = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard file >= 0, bound == 0, chmod(path, 0o600) == 0, Darwin.listen(file, 128) == 0 else {
      Darwin.close(file)
      return
    }
    _ = fcntl(file, F_SETFL, O_NONBLOCK)
    _ = fcntl(file, F_SETFD, FD_CLOEXEC)
    let source = DispatchSource.makeReadSource(fileDescriptor: file, queue: queue)
    source.setEventHandler { [weak self] in while self?.accept(from: file) == true {} }
    source.setCancelHandler { Darwin.close(file) }
    source.resume()
    self.source = source
  }

  private func accept(from file: Int32) -> Bool {
    let client = Darwin.accept(file, nil, nil)
    guard client >= 0 else { return false }
    defer { Darwin.close(client) }
    _ = fcntl(client, F_SETFL, 0)
    var limit = timeval(tv_sec: 0, tv_usec: 500_000)
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    var data = Data(), chunk = [UInt8](repeating: 0, count: 16_384)
    let end = DispatchTime.now() + 1
    while data.count < 4_000_000, .now() < end {
      let count = read(client, &chunk, chunk.count)
      if count <= 0 { break }
      data.append(contentsOf: chunk.prefix(count))
    }
    if let message = ClaudeMessage(data) {
      DispatchQueue.main.async { [weak self] in self?.onEvent(message.tab, message.event) }
    }
    return true
  }
}
