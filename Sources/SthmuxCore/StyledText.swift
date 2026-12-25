import Foundation

public enum StyledText {
  private static let off = "\u{1B}[0m"

  public static func lines(_ text: String, limit: Int) -> [String] {
    let all = Array(text.unicodeScalars)
    var result: [String] = [], line = String.UnicodeScalarView(), styles: [String] = [], hasText = false, isFresh = true, index = 0

    func endLine() {
      if styles.isEmpty {
        while line.last == " " || line.last == "\t" { line.removeLast() }
      } else {
        line.append(contentsOf: off.unicodeScalars)
      }
      result.append(hasText ? String(line) : "")
      line = String.UnicodeScalarView(styles.joined().unicodeScalars)
      (hasText, isFresh) = (false, true)
    }

    while index < all.count {
      let scalar = all[index]
      if scalar == "\u{1B}" {
        let (next, codes) = skip(all, from: index + 1)
        index = next
        guard let codes else { continue }
        let isOff = codes.isEmpty || codes == "0"
        if isOff && styles.isEmpty { continue }
        let style = "\u{1B}[\(codes)m"
        if isOff && isFresh {
          line.removeAll()
        } else {
          line.append(contentsOf: (isOff ? off : style).unicodeScalars)
        }
        styles = isOff ? [] : (codes.hasPrefix("0;") ? [] : styles.suffix(31)) + [style]
        continue
      }
      index += 1
      if scalar == "\n" {
        endLine()
      } else if scalar == "\t" || !isControl(scalar) {
        line.append(scalar)
        isFresh = false
        if !styles.isEmpty || (scalar != " " && scalar != "\t") { hasText = true }
      }
    }
    endLine()
    while result.last?.isEmpty == true { result.removeLast() }
    return result.suffix(limit)
  }

  private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
    if scalar.value >= 0x20 && scalar.value < 0x7F { return false }
    let kind = scalar.properties.generalCategory
    return kind == .control || (kind == .format && !scalar.properties.isJoinControl)
  }

  private static func skip(_ all: [Unicode.Scalar], from start: Int) -> (next: Int, codes: String?) {
    guard start < all.count else { return (start, nil) }
    var index = start + 1
    switch all[start] {
    case "[":
      while index < all.count, (0x20...0x3F).contains(all[index].value) { index += 1 }
      guard index < all.count else { return (index, nil) }
      let codes = all[(start + 1)..<index]
      guard all[index] == "m", codes.allSatisfy({ ("0"..."9").contains($0) || $0 == ";" || $0 == ":" }) else { return (index + 1, nil) }
      return (index + 1, String(String.UnicodeScalarView(codes)))
    case "]", "P", "X", "^", "_":
      while index < all.count, all[index] != "\u{7}" {
        if all[index] == "\u{1B}" { return (index + 1 < all.count && all[index + 1] == "\\" ? index + 2 : index, nil) }
        index += 1
      }
      return (index + 1, nil)
    default:
      index = start
      while index < all.count, (0x20...0x2F).contains(all[index].value) { index += 1 }
      return (index + 1, nil)
    }
  }
}
