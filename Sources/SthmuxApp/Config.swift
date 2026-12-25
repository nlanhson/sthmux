import AppKit
import GhosttyKit

final class Config {
  let raw: ghostty_config_t

  static var defaults: String? { Bundle.main.path(forResource: "sthmux", ofType: "conf") }
  static var ownFile: String? {
    let environment = ProcessInfo.processInfo.environment
    guard environment["STHMUX_CONFIG"] == nil else { return nil }
    let home = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory() + "/.config"
    return home + "/sthmux/config"
  }

  static func ready(_ own: String, from defaults: String?) -> URL? {
    let file = URL(filePath: own), files = FileManager.default
    if files.fileExists(atPath: own) { return file }
    guard let defaults, let text = files.contents(atPath: defaults) else { return nil }
    try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    return files.createFile(atPath: own, contents: text) ? file : nil
  }

  init(file: String? = nil, extra: String? = Config.defaults, own: String? = Config.ownFile) {
    Engine.boot
    raw = ghostty_config_new()
    if let file = file ?? ProcessInfo.processInfo.environment["STHMUX_CONFIG"] {
      ghostty_config_load_file(raw, file)
    } else {
      ghostty_config_load_default_files(raw)
    }
    ghostty_config_load_recursive_files(raw)
    if let extra { ghostty_config_load_file(raw, extra) }
    if let own, FileManager.default.isReadableFile(atPath: own) { ghostty_config_load_file(raw, own) }
    ghostty_config_finalize(raw)
  }

  deinit { ghostty_config_free(raw) }

  private func read<T>(_ key: String, _ value: inout T) -> Bool {
    ghostty_config_get(raw, &value, key, UInt(key.utf8.count))
  }

  func flag(_ key: String) -> Bool {
    var value = false
    return read(key, &value) && value
  }

  func number(_ key: String) -> Double? {
    var value = 0.0
    return read(key, &value) ? value : nil
  }

  var textSize: Double {
    var value: Float = 0
    return read("font-size", &value) ? Double(value) : 0
  }

  func text(_ key: String) -> String? {
    var value: UnsafePointer<CChar>?
    guard read(key, &value), let value else { return nil }
    return String(cString: value)
  }

  func color(_ key: String) -> NSColor? {
    var value = ghostty_config_color_s()
    guard read(key, &value) else { return nil }
    return NSColor(srgbRed: Double(value.r) / 255, green: Double(value.g) / 255, blue: Double(value.b) / 255, alpha: 1)
  }

  var problems: [String] {
    (0..<ghostty_config_diagnostics_count(raw)).map { String(cString: ghostty_config_get_diagnostic(raw, $0).message) }
  }
}
