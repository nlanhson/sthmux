import Foundation
import Testing
@testable import SthmuxCore

private final class Folder {
  let url = FileManager.default.temporaryDirectory.appending(path: "sthmux-\(UUID().uuidString)")
  var store: StateStore { StateStore(folder: url) }
  func file(_ name: String) -> URL { url.appending(path: name) }
  deinit { try? FileManager.default.removeItem(at: url) }
}

private func sample(_ folder: String = "/usr") -> SavedState {
  var w = Workspace(folder: folder)
  let item = w.split(w.focusedPane.id, .right, .terminal(folder: "/usr/bin"))
  let chat = SavedState.Chat(sessionID: "abc", launch: Launch(arguments: ["--model", "opus"], folder: "/usr/bin", configDir: nil))
  return SavedState(workspace: w, window: CGRect(x: 1, y: 2, width: 900, height: 700), sideOpen: false, chats: [item: chat])
}

@Test func savesAndLoads() throws {
  let folder = Folder(), state = sample()
  #expect(folder.store.load() == nil)
  try folder.store.save(state)
  #expect(folder.store.load() == state)
}

@Test func onlyTheOwnerCanReadIt() throws {
  let folder = Folder()
  try folder.store.save(sample())
  try folder.store.saveText("secret", for: UUID())
  let mode = { (url: URL) in try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int }
  #expect(try mode(folder.url) == 0o700)
}

@Test(arguments: ["", "{", "{\"version\":1}", "null"])
func aDamagedFileFallsBackToTheOneBefore(text: String) throws {
  let folder = Folder(), old = sample("/usr"), new = sample("/usr/lib")
  try folder.store.save(old)
  try folder.store.save(new)
  try text.write(to: folder.file("state.json"), atomically: true, encoding: .utf8)
  #expect(folder.store.load() == old)
  #expect(try String(contentsOf: folder.file("state.bad.json"), encoding: .utf8) == text)
}

@Test func twoDamagedFilesMeanAFreshStart() throws {
  let folder = Folder()
  try folder.store.save(sample())
  try folder.store.save(sample())
  for name in ["state.json", "state.previous.json"] { try "x".write(to: folder.file(name), atomically: true, encoding: .utf8) }
  #expect(folder.store.load() == nil)
  try folder.store.save(sample())
  #expect(folder.store.load() != nil)
}

@Test func aLayoutThatDoesNotAddUpIsDamaged() throws {
  let folder = Folder()
  try folder.store.save(sample())
  var json = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.file("state.json"))) as! [String: Any]
  var workspace = json["workspace"] as! [String: Any]
  workspace["active"] = UUID().uuidString
  json["workspace"] = workspace
  try JSONSerialization.data(withJSONObject: json).write(to: folder.file("state.json"))
  #expect(folder.store.load() == nil)
}

@Test func aMissingFolderBecomesHome() throws {
  let folder = Folder()
  try folder.store.save(sample("/no/such/place"))
  let folders = folder.store.load()!.workspace.items.values.map(\.folder)
  #expect(Set(folders) == ["/usr/bin", NSHomeDirectory()])
}

@Test func textIsCutCleanedAndRemoved() throws {
  let folder = Folder(), a = UUID(), b = UUID()
  try folder.store.saveText((1...5000).map { "line \($0)" }.joined(separator: "\n") + "\n\n\n", for: a)
  let text = try String(contentsOf: folder.store.textFile(for: a)!, encoding: .utf8)
  #expect(text.hasPrefix("line 1001\n"))
  #expect(text.hasSuffix("line 5000\n"))
  try folder.store.saveText("a\u{1B}[31mb\u{7}\tc é 🌙\n", for: b)
  #expect(try String(contentsOf: folder.store.textFile(for: b)!, encoding: .utf8) == "a\u{1B}[31mb\tc é 🌙\u{1B}[0m\n")
  folder.store.removeTexts(except: [b])
  #expect(folder.store.textFile(for: a) == nil)
  #expect(folder.store.textFile(for: b) != nil)
  try folder.store.saveText("  \n\n", for: b)
  #expect(folder.store.textFile(for: b) != nil)
}

@Test func oldTextKeepsItsColorsAndNothingElse() {
  let esc = "\u{1B}", off = "\u{1B}[0m"
  let clean = { StyledText.lines($0, limit: 100) }
  #expect(clean("\(esc)[1;38:2::200:100:50m~/x\(off) $") == ["\(esc)[1;38:2::200:100:50m~/x\(off) $"])
  #expect(clean("a\(esc)]0;title\u{7}b\(esc)]52;c;cm0=\(esc)\\c\(esc)[2Jd\(esc)[?25le\(esc)Pq1\(esc)\\f\(esc)(Bg\r") == ["abcdefg"])
  #expect(clean("\(esc)[41mred\n  still\n\(off)plain") == ["\(esc)[41mred\(off)", "\(esc)[41m  still\(off)", "plain"])
  #expect(clean("\(esc)[41mred\n\n\(off)plain") == ["\(esc)[41mred\(off)", "", "plain"])
  #expect(clean("word    \n\(esc)[41m bar  \(off)   ") == ["word", "\(esc)[41m bar  \(off)"])
  #expect(clean("a\n\n  \n\(esc)[41m\(off)\n") == ["a"])
  #expect(clean("cut \(esc)[3") == ["cut"])
  #expect(clean("cut \(esc)]0;never ends") == ["cut"])
  #expect(StyledText.lines("1\n2\n3", limit: 2) == ["2", "3"])
}
