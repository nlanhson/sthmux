import AppKit
import GhosttyKit
import SthmuxCore

struct ReaderKeys {
  private struct Press: Hashable {
    var key: String
    var mods: UInt32
  }

  private static let physical: [UInt16: ghostty_input_key_e] = [
    18: GHOSTTY_KEY_DIGIT_1, 19: GHOSTTY_KEY_DIGIT_2, 20: GHOSTTY_KEY_DIGIT_3, 21: GHOSTTY_KEY_DIGIT_4, 23: GHOSTTY_KEY_DIGIT_5,
    22: GHOSTTY_KEY_DIGIT_6, 26: GHOSTTY_KEY_DIGIT_7, 28: GHOSTTY_KEY_DIGIT_8, 25: GHOSTTY_KEY_DIGIT_9, 36: GHOSTTY_KEY_ENTER,
    48: GHOSTTY_KEY_TAB, 53: GHOSTTY_KEY_ESCAPE, 24: GHOSTTY_KEY_EQUAL, 33: GHOSTTY_KEY_BRACKET_LEFT, 30: GHOSTTY_KEY_BRACKET_RIGHT,
    123: GHOSTTY_KEY_ARROW_LEFT, 124: GHOSTTY_KEY_ARROW_RIGHT, 125: GHOSTTY_KEY_ARROW_DOWN, 126: GHOSTTY_KEY_ARROW_UP,
  ]

  private static let actions: [(String, Command)] = [
    ("new_tab", .newItem), ("new_window", .newSide), ("close_surface", .closeItem), ("close_tab:this", .closeSide), ("close_window", .closeSide),
    ("new_split:right", .split(.right)), ("new_split:down", .split(.bottom)), ("new_split:left", .split(.left)), ("new_split:up", .split(.top)),
    ("goto_split:left", .focus(.left)), ("goto_split:right", .focus(.right)), ("goto_split:up", .focus(.top)), ("goto_split:down", .focus(.bottom)),
    ("goto_split:next", .nextPane), ("goto_split:previous", .previousPane), ("equalize_splits", .equalize), ("toggle_split_zoom", .zoom),
    ("resize_split:left,10", .resize(.left, 10)), ("resize_split:right,10", .resize(.right, 10)),
    ("resize_split:up,10", .resize(.top, 10)), ("resize_split:down,10", .resize(.bottom, 10)),
    ("next_tab", .nextItem), ("previous_tab", .previousItem), ("last_tab", .side(-1)), ("undo", .reopen), ("toggle_fullscreen", .fullScreen),
    ("start_search", .find), ("navigate_search:next", .findStep(1)), ("navigate_search:previous", .findStep(-1)),
    ("search_selection", .findSelection), ("open_config", .openConfig), ("reload_config", .reloadConfig), ("quit", .quit),
  ] + (1...8).map { ("goto_tab:\($0)", .side($0 - 1)) }

  private static let extras: [(String, NSEvent.ModifierFlags, Command)] = [
    ("f", .command, .find), ("g", .command, .findStep(1)), ("g", [.command, .shift], .findStep(-1)), ("e", .command, .findSelection),
    ("f", [.command, .shift], .findEnd), ("z", .command, .reopen), ("t", [.command, .shift], .reopen), ("[", [.command, .shift], .previousItem), ("]", [.command, .shift], .nextItem),
  ]

  private var table: [Press: Command] = [:]

  init(_ config: Config) {
    for (key, flags, command) in Self.extras { table[Press(key: key, mods: Keys.mods(flags).rawValue)] = command }
    for (name, command) in Self.actions {
      let trigger = ghostty_config_trigger(config.raw, name, UInt(name.utf8.count))
      let mods = trigger.mods.rawValue
      switch trigger.tag {
      case GHOSTTY_TRIGGER_UNICODE:
        if let scalar = Unicode.Scalar(trigger.key.unicode) { table[Press(key: String(Character(scalar)), mods: mods)] = command }
      case GHOSTTY_TRIGGER_PHYSICAL where trigger.key.physical != GHOSTTY_KEY_UNIDENTIFIED:
        table[Press(key: "#\(trigger.key.physical.rawValue)", mods: mods)] = command
      default: break
      }
    }
  }

  func command(for event: NSEvent) -> Command? {
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    guard !flags.isDisjoint(with: [.command, .control]) else { return nil }
    let mods = Keys.mods(flags).rawValue, text = event.characters(byApplyingModifiers: [])?.lowercased() ?? ""
    if let key = Self.physical[event.keyCode], let found = table[Press(key: "#\(key.rawValue)", mods: mods)] { return found }
    return table[Press(key: text, mods: mods)] ?? Actions.ownCommand(key: text, modifiers: flags)
  }
}
