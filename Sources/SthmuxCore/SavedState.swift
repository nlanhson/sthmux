import Foundation

public struct SavedState: Codable, Equatable, Sendable {
  public struct Chat: Codable, Equatable, Sendable {
    public var sessionID: String?
    public var launch: Launch
    public init(sessionID: String?, launch: Launch) { (self.sessionID, self.launch) = (sessionID, launch) }
  }

  public var version = 1
  public var workspace: Workspace
  public var window: CGRect
  public var sideOpen: Bool
  public var chats: [ItemID: Chat]
  public var textSizes: [ItemID: Double]?
  public var sideWidth: Double?

  public init(workspace: Workspace, window: CGRect, sideOpen: Bool, chats: [ItemID: Chat], textSizes: [ItemID: Double]? = nil, sideWidth: Double? = nil) {
    (self.workspace, self.window, self.sideOpen, self.chats, self.textSizes) = (workspace, window, sideOpen, chats, textSizes)
    self.sideWidth = sideWidth
  }
}

public final class StateStore {
  public let folder: URL
  private let files = FileManager.default
  private var main: URL { folder.appending(path: "state.json") }
  private var previous: URL { folder.appending(path: "state.previous.json") }
  private var texts: URL { folder.appending(path: "text") }

  public init(folder: URL) {
    self.folder = folder
    for url in [folder, texts] {
      try? files.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
  }

  public final class Lock {
    private let file: Int32
    fileprivate init(file: Int32) { self.file = file }
    public func release() { close(file) }
  }

  public func lock(within seconds: Double = 0) -> Lock? {
    let file = open(folder.appending(path: "lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard file >= 0 else { return Lock(file: -1) }
    let end = Date(timeIntervalSinceNow: seconds)
    while flock(file, LOCK_EX | LOCK_NB) != 0 {
      guard Date() < end else {
        close(file)
        return nil
      }
      usleep(50_000)
    }
    return Lock(file: file)
  }

  public func load() -> SavedState? {
    if let state = read(main) { return state }
    if files.fileExists(atPath: main.path) {
      let bad = folder.appending(path: "state.bad.json")
      try? files.removeItem(at: bad)
      try? files.moveItem(at: main, to: bad)
    }
    return read(previous)
  }

  private func read(_ url: URL) -> SavedState? {
    guard let data = try? Data(contentsOf: url), var state = try? JSONDecoder().decode(SavedState.self, from: data),
          state.workspace.isSound else { return nil }
    state.workspace.replaceFolders { path in
      var isFolder: ObjCBool = false
      return files.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue ? path : NSHomeDirectory()
    }
    return state
  }

  public func save(_ state: SavedState) throws {
    let data = try JSONEncoder().encode(state)
    if files.fileExists(atPath: main.path) {
      try? files.removeItem(at: previous)
      try? files.copyItem(at: main, to: previous)
    }
    try data.write(to: main, options: .atomic)
  }

  private func text(_ item: ItemID) -> URL { texts.appending(path: item.uuidString + ".ansi") }

  public func saveText(_ text: String, for item: ItemID) throws {
    let lines = StyledText.lines(text, limit: 4_000)
    guard !lines.isEmpty else { return }
    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: self.text(item), options: .atomic)
  }

  public func textFile(for item: ItemID) -> URL? {
    let url = text(item)
    return files.fileExists(atPath: url.path) ? url : nil
  }

  public func removeTexts(except items: Set<ItemID>) {
    for url in (try? files.contentsOfDirectory(at: texts, includingPropertiesForKeys: nil)) ?? []
    where url.pathExtension != "ansi" || !items.contains(UUID(uuidString: url.deletingPathExtension().lastPathComponent) ?? UUID()) {
      try? files.removeItem(at: url)
    }
  }
}
