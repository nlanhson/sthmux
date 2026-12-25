import AppKit
import GhosttyKit
import SthmuxCore

enum Command: Equatable {
  case newItem, newSide, closeItem, closeSide, side(Int), item(Int), nextItem, previousItem
  case split(Edge), focus(Edge), nextPane, previousPane, equalize, resize(Edge, Int), zoom
  case find, findStep(Int), findSelection, findEnd
  case reopen, fullScreen, openConfig, reloadConfig, toggleSide, nextWaiting, quit
}

enum Actions {
  static func command(for action: ghostty_action_s) -> Command? {
    let detail = action.action
    switch action.tag {
    case GHOSTTY_ACTION_NEW_TAB: return .newItem
    case GHOSTTY_ACTION_NEW_WINDOW: return .newSide
    case GHOSTTY_ACTION_CLOSE_WINDOW: return .closeSide
    case GHOSTTY_ACTION_CLOSE_TAB: return detail.close_tab_mode == GHOSTTY_ACTION_CLOSE_TAB_MODE_THIS ? .closeSide : nil
    case GHOSTTY_ACTION_EQUALIZE_SPLITS: return .equalize
    case GHOSTTY_ACTION_TOGGLE_SPLIT_ZOOM: return .zoom
    case GHOSTTY_ACTION_UNDO: return .reopen
    case GHOSTTY_ACTION_TOGGLE_FULLSCREEN: return .fullScreen
    case GHOSTTY_ACTION_OPEN_CONFIG: return .openConfig
    case GHOSTTY_ACTION_RELOAD_CONFIG: return .reloadConfig
    case GHOSTTY_ACTION_QUIT: return .quit
    case GHOSTTY_ACTION_GOTO_TAB: return tab(detail.goto_tab)
    case GHOSTTY_ACTION_NEW_SPLIT: return edge(detail.new_split).map(Command.split)
    case GHOSTTY_ACTION_GOTO_SPLIT: return pane(detail.goto_split)
    case GHOSTTY_ACTION_RESIZE_SPLIT: return edge(detail.resize_split.direction).map { .resize($0, Int(detail.resize_split.amount)) }
    default: return nil
    }
  }

  static func ownCommand(key: String, modifiers: NSEvent.ModifierFlags) -> Command? {
    switch modifiers.intersection([.command, .control, .option, .shift]) {
    case .command where key == "b": return .toggleSide
    case [.command, .control] where key == "t": return .reopen
    case [.command, .shift] where key == "u": return .nextWaiting
    case .control:
      guard let number = Int(key), (1...9).contains(number) else { return nil }
      return .item(number == 9 ? -1 : number - 1)
    default: return nil
    }
  }

  private static func tab(_ tab: ghostty_action_goto_tab_e) -> Command? {
    switch tab {
    case GHOSTTY_GOTO_TAB_NEXT: .nextItem
    case GHOSTTY_GOTO_TAB_PREVIOUS: .previousItem
    case GHOSTTY_GOTO_TAB_LAST: .side(-1)
    default: tab.rawValue > 0 ? .side(Int(tab.rawValue) - 1) : nil
    }
  }

  private static func pane(_ target: ghostty_action_goto_split_e) -> Command? {
    switch target {
    case GHOSTTY_GOTO_SPLIT_LEFT: .focus(.left)
    case GHOSTTY_GOTO_SPLIT_RIGHT: .focus(.right)
    case GHOSTTY_GOTO_SPLIT_UP: .focus(.top)
    case GHOSTTY_GOTO_SPLIT_DOWN: .focus(.bottom)
    case GHOSTTY_GOTO_SPLIT_NEXT: .nextPane
    case GHOSTTY_GOTO_SPLIT_PREVIOUS: .previousPane
    default: nil
    }
  }

  private static func edge(_ direction: ghostty_action_split_direction_e) -> Edge? {
    switch direction {
    case GHOSTTY_SPLIT_DIRECTION_LEFT: .left
    case GHOSTTY_SPLIT_DIRECTION_RIGHT: .right
    case GHOSTTY_SPLIT_DIRECTION_UP: .top
    case GHOSTTY_SPLIT_DIRECTION_DOWN: .bottom
    default: nil
    }
  }

  private static func edge(_ direction: ghostty_action_resize_split_direction_e) -> Edge? {
    switch direction {
    case GHOSTTY_RESIZE_SPLIT_LEFT: .left
    case GHOSTTY_RESIZE_SPLIT_RIGHT: .right
    case GHOSTTY_RESIZE_SPLIT_UP: .top
    case GHOSTTY_RESIZE_SPLIT_DOWN: .bottom
    default: nil
    }
  }
}
