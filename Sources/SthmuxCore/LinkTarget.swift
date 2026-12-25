import Foundation
import UniformTypeIdentifiers

public enum LinkTarget: Equatable, Sendable {
  case open(URL), read(String), reveal(URL), none

  public init(_ text: String, folder: String) {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    self = .none
    guard !text.isEmpty else { return }
    if let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme != "file" {
      if ["http", "https", "mailto"].contains(scheme) {
        self = .open(url)
        return
      }
    }
    let path = text.hasPrefix("file:") ? URL(string: text)?.path ?? "" : text
    guard !path.isEmpty else { return }
    let whole = (path as NSString).expandingTildeInPath
    let base = whole.hasPrefix("/") ? whole : folder + "/" + whole
    for end in ["", #"(:\d+){1,2}$"#, #"#L?[\w-]*$"#, #"[.,;:)\]'"]+$"#] {
      let short = end.isEmpty ? base : base.replacingOccurrences(of: end, with: "", options: .regularExpression)
      if (end.isEmpty || short != base), let found = LinkTarget(file: URL(filePath: short).standardizedFileURL.path) {
        self = found
        return
      }
    }
  }

  private init?(file path: String) {
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) else { return nil }
    let url = URL(filePath: path)
    guard !isFolder.boolValue, (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
      self = .reveal(url)
      return
    }
    let type = UTType(filenameExtension: url.pathExtension)
    if let type, [.image, .pdf, .audiovisualContent, .html].contains(where: type.conforms(to:)) {
      self = .open(url)
    } else {
      self = LinkTarget.isText(url) ? .read(path) : .reveal(url)
    }
  }

  private static func isText(_ url: URL) -> Bool {
    guard let file = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? file.close() }
    return (try? file.read(upToCount: 8_192))?.contains(0) != true
  }
}
