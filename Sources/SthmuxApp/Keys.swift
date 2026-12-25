import AppKit
import GhosttyKit

enum Keys {
  static func mods(_ flags: NSEvent.ModifierFlags) -> ghostty_input_mods_e {
    let table: [(Bool, ghostty_input_mods_e)] = [
      (flags.contains(.shift), GHOSTTY_MODS_SHIFT), (flags.contains(.control), GHOSTTY_MODS_CTRL),
      (flags.contains(.option), GHOSTTY_MODS_ALT), (flags.contains(.command), GHOSTTY_MODS_SUPER),
      (flags.contains(.capsLock), GHOSTTY_MODS_CAPS),
      (has(flags, NX_DEVICERSHIFTKEYMASK), GHOSTTY_MODS_SHIFT_RIGHT), (has(flags, NX_DEVICERCTLKEYMASK), GHOSTTY_MODS_CTRL_RIGHT),
      (has(flags, NX_DEVICERALTKEYMASK), GHOSTTY_MODS_ALT_RIGHT), (has(flags, NX_DEVICERCMDKEYMASK), GHOSTTY_MODS_SUPER_RIGHT),
    ]
    return ghostty_input_mods_e(table.reduce(0) { $1.0 ? $0 | $1.1.rawValue : $0 })
  }

  private static func has(_ flags: NSEvent.ModifierFlags, _ mask: Int32) -> Bool { flags.rawValue & UInt(mask) != 0 }

  static func flags(_ mods: ghostty_input_mods_e) -> NSEvent.ModifierFlags {
    var flags: NSEvent.ModifierFlags = []
    if mods.rawValue & GHOSTTY_MODS_SHIFT.rawValue != 0 { flags.insert(.shift) }
    if mods.rawValue & GHOSTTY_MODS_CTRL.rawValue != 0 { flags.insert(.control) }
    if mods.rawValue & GHOSTTY_MODS_ALT.rawValue != 0 { flags.insert(.option) }
    if mods.rawValue & GHOSTTY_MODS_SUPER.rawValue != 0 { flags.insert(.command) }
    return flags
  }

  static func input(_ event: NSEvent, _ action: ghostty_input_action_e, _ translated: NSEvent.ModifierFlags? = nil) -> ghostty_input_key_s {
    var key = ghostty_input_key_s()
    key.action = action
    key.keycode = UInt32(event.keyCode)
    key.mods = mods(event.modifierFlags)
    key.consumed_mods = mods((translated ?? event.modifierFlags).subtracting([.control, .command]))
    if event.type == .keyDown || event.type == .keyUp {
      key.unshifted_codepoint = event.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0
    }
    return key
  }

  static func text(_ event: NSEvent) -> String? {
    guard let text = event.characters else { return nil }
    guard text.count == 1, let scalar = text.unicodeScalars.first else { return text }
    if scalar.value < 0x20 { return event.characters(byApplyingModifiers: event.modifierFlags.subtracting(.control)) }
    return (0xF700...0xF8FF).contains(scalar.value) ? nil : text
  }

  static func isControl(_ text: String?) -> Bool {
    guard let scalars = text?.unicodeScalars, scalars.count == 1 else { return false }
    return scalars.first!.value < 0x20
  }

  static func movesAfterCommit(_ event: NSEvent) -> Bool {
    switch event.keyCode {
    case 124, 125, 126: true
    case 123: !event.modifierFlags.isDisjoint(with: [.shift, .control, .option, .command])
    default: false
    }
  }

  static func isDown(_ event: NSEvent) -> Bool? {
    let flags = event.modifierFlags
    return switch event.keyCode {
    case 0x39: flags.contains(.capsLock)
    case 0x38: flags.contains(.shift)
    case 0x3B: flags.contains(.control)
    case 0x3A: flags.contains(.option)
    case 0x37: flags.contains(.command)
    case 0x3C: has(flags, NX_DEVICERSHIFTKEYMASK)
    case 0x3E: has(flags, NX_DEVICERCTLKEYMASK)
    case 0x3D: has(flags, NX_DEVICERALTKEYMASK)
    case 0x36: has(flags, NX_DEVICERCMDKEYMASK)
    default: nil
    }
  }
}

extension NSEvent {
  func with(characters: String, plain: String, flags: NSEvent.ModifierFlags) -> NSEvent? {
    NSEvent.keyEvent(with: type, location: locationInWindow, modifierFlags: flags, timestamp: timestamp,
                     windowNumber: windowNumber, context: nil, characters: characters,
                     charactersIgnoringModifiers: plain, isARepeat: isARepeat, keyCode: keyCode)
  }
}
