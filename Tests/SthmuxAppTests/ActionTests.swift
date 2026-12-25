import AppKit
import GhosttyKit
import SthmuxCore
import Testing
@testable import SthmuxApp

private func action(_ tag: ghostty_action_tag_e, _ fill: (inout ghostty_action_u) -> Void = { _ in }) -> ghostty_action_s {
  var action = ghostty_action_s()
  action.tag = tag
  fill(&action.action)
  return action
}

private func tab(_ number: Int32) -> ghostty_action_s {
  action(GHOSTTY_ACTION_GOTO_TAB) { $0.goto_tab = ghostty_action_goto_tab_e(number) }
}

@MainActor @Test func plainActionsBecomeCommands() {
  let table: [(ghostty_action_tag_e, Command)] = [
    (GHOSTTY_ACTION_NEW_TAB, .newItem), (GHOSTTY_ACTION_NEW_WINDOW, .newSide), (GHOSTTY_ACTION_CLOSE_WINDOW, .closeSide),
    (GHOSTTY_ACTION_EQUALIZE_SPLITS, .equalize), (GHOSTTY_ACTION_TOGGLE_SPLIT_ZOOM, .zoom), (GHOSTTY_ACTION_UNDO, .reopen),
    (GHOSTTY_ACTION_TOGGLE_FULLSCREEN, .fullScreen), (GHOSTTY_ACTION_OPEN_CONFIG, .openConfig), (GHOSTTY_ACTION_QUIT, .quit),
    (GHOSTTY_ACTION_RELOAD_CONFIG, .reloadConfig),
  ]
  for (tag, command) in table { #expect(Actions.command(for: action(tag)) == command) }
}

@MainActor @Test func leftOutActionsDoNothing() {
  for tag in [GHOSTTY_ACTION_TOGGLE_COMMAND_PALETTE, GHOSTTY_ACTION_INSPECTOR, GHOSTTY_ACTION_REDO, GHOSTTY_ACTION_RING_BELL,
              GHOSTTY_ACTION_DESKTOP_NOTIFICATION, GHOSTTY_ACTION_CHECK_FOR_UPDATES, GHOSTTY_ACTION_TOGGLE_QUICK_TERMINAL] {
    #expect(Actions.command(for: action(tag)) == nil)
  }
}

@MainActor @Test func tabNumbersPickSideTabsAndNextPicksPaneTabs() {
  #expect(Actions.command(for: tab(3)) == .side(2))
  #expect(Actions.command(for: tab(GHOSTTY_GOTO_TAB_LAST.rawValue)) == .side(-1))
  #expect(Actions.command(for: tab(GHOSTTY_GOTO_TAB_NEXT.rawValue)) == .nextItem)
  #expect(Actions.command(for: tab(GHOSTTY_GOTO_TAB_PREVIOUS.rawValue)) == .previousItem)
}

@MainActor @Test func splitActionsKeepTheirDirection() {
  #expect(Actions.command(for: action(GHOSTTY_ACTION_NEW_SPLIT) { $0.new_split = GHOSTTY_SPLIT_DIRECTION_DOWN }) == .split(.bottom))
  #expect(Actions.command(for: action(GHOSTTY_ACTION_NEW_SPLIT) { $0.new_split = GHOSTTY_SPLIT_DIRECTION_RIGHT }) == .split(.right))
  #expect(Actions.command(for: action(GHOSTTY_ACTION_GOTO_SPLIT) { $0.goto_split = GHOSTTY_GOTO_SPLIT_LEFT }) == .focus(.left))
  #expect(Actions.command(for: action(GHOSTTY_ACTION_GOTO_SPLIT) { $0.goto_split = GHOSTTY_GOTO_SPLIT_NEXT }) == .nextPane)
  #expect(Actions.command(for: action(GHOSTTY_ACTION_RESIZE_SPLIT) {
    $0.resize_split = ghostty_action_resize_split_s(amount: 10, direction: GHOSTTY_RESIZE_SPLIT_UP)
  }) == .resize(.top, 10))
}

@MainActor @Test func closingOtherTabsIsNotSupported() {
  #expect(Actions.command(for: action(GHOSTTY_ACTION_CLOSE_TAB) { $0.close_tab_mode = GHOSTTY_ACTION_CLOSE_TAB_MODE_THIS }) == .closeSide)
  #expect(Actions.command(for: action(GHOSTTY_ACTION_CLOSE_TAB) { $0.close_tab_mode = GHOSTTY_ACTION_CLOSE_TAB_MODE_OTHER }) == nil)
}

@MainActor @Test func ownKeys() {
  #expect(Actions.ownCommand(key: "b", modifiers: .command) == .toggleSide)
  #expect(Actions.ownCommand(key: "t", modifiers: [.command, .control]) == .reopen)
  #expect(Actions.ownCommand(key: "u", modifiers: [.command, .shift]) == .nextWaiting)
  #expect(Actions.ownCommand(key: "u", modifiers: .command) == nil)
  #expect(Actions.ownCommand(key: "1", modifiers: .control) == .item(0))
  #expect(Actions.ownCommand(key: "8", modifiers: .control) == .item(7))
  #expect(Actions.ownCommand(key: "9", modifiers: .control) == .item(-1))
  #expect(Actions.ownCommand(key: "b", modifiers: [.command, .capsLock]) == .toggleSide)
  #expect(Actions.ownCommand(key: "b", modifiers: [.command, .shift]) == nil)
  #expect(Actions.ownCommand(key: "0", modifiers: .control) == nil)
  #expect(Actions.ownCommand(key: "b", modifiers: []) == nil)
}
