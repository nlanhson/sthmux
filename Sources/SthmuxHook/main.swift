import Foundation

let environment = ProcessInfo.processInfo.environment
guard let path = environment["STHMUX_SOCKET"], let tab = environment["STHMUX_TAB"], let kind = CommandLine.arguments.dropFirst().first else { exit(0) }

func mark(_ value: [String: Any]) -> String {
  let bytes = (try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys)) ?? Data()
  return String(bytes.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 36)
}

func read(_ data: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: data) as? [String: Any] }

func whole(_ data: Data) -> Data {
  let text = String(decoding: data, as: UTF8.self)
  return Data(text.replacingOccurrences(of: #"\\u[dD][89a-fA-F][0-9a-fA-F]{2}"#, with: #"\\ufffd"#, options: .regularExpression).utf8)
}

var message: [String: Any] = ["tab": tab, "kind": kind]
switch kind {
case "started":
  var launch: [String: Any] = ["arguments": Array(CommandLine.arguments.dropFirst(2)), "folder": FileManager.default.currentDirectoryPath]
  launch["configDir"] = environment["CLAUDE_CONFIG_DIR"]
  message["launch"] = launch
case "hook":
  let input = FileHandle.standardInput.readDataToEndOfFile()
  guard var payload = read(input) ?? read(whole(input)) else { exit(0) }
  let keep: Set = ["hook_event_name", "session_id", "agent_id", "tool_name", "source"]
  let toolInput = payload["tool_input"] as? [String: Any], file = toolInput?["file_path"]
  let tasks = (payload["background_tasks"] as? [[String: Any]])?.compactMap { $0["type"] as? String }
  payload = payload.filter { keep.contains($0.key) }
  if let input = toolInput { payload["input"] = mark(input) }
  if let file { payload["tool_input"] = ["file_path": file] }
  if let tasks { payload["background_tasks"] = tasks.map { ["type": $0] } }
  message["payload"] = payload
default: break
}

guard let data = try? JSONSerialization.data(withJSONObject: message) else { exit(0) }
signal(SIGPIPE, SIG_IGN)
alarm(1)
signal(SIGALRM) { _ in _exit(0) }

let file = socket(AF_UNIX, SOCK_STREAM, 0)
var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
let fits = path.utf8.count < MemoryLayout.size(ofValue: address.sun_path)
guard file >= 0, fits else { exit(0) }
withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
let joined = withUnsafePointer(to: &address) {
  $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(file, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
}
guard joined == 0 else { exit(0) }
data.withUnsafeBytes { bytes in
  var sent = 0
  while sent < bytes.count {
    let count = write(file, bytes.baseAddress! + sent, bytes.count - sent)
    if count <= 0 { break }
    sent += count
  }
}
close(file)
