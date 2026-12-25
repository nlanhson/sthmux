import AppKit
import os
import GhosttyKit

public final class Engine {
  static let shared = Engine()

  static let boot: Void = {
    if ghostty_init(UInt(CommandLine.argc), CommandLine.unsafeArgv) != GHOSTTY_SUCCESS {
      fatalError("The terminal engine did not start")
    }
  }()

  static var version: String {
    let info = ghostty_info()
    return String(decoding: UnsafeRawBufferPointer(start: info.version, count: Int(info.version_len)), as: UTF8.self)
  }

  private(set) var config = Config()
  private(set) var app: ghostty_app_t!
  private var onAction: (TerminalView?, ghostty_action_s) -> Bool = { _, _ in false }

  func start(onAction: @escaping (TerminalView?, ghostty_action_s) -> Bool) {
    self.onAction = onAction
    var runtime = ghostty_runtime_config_s(
      userdata: Unmanaged.passUnretained(self).toOpaque(),
      supports_selection_clipboard: true,
      wakeup_cb: { _ in Engine.wakeUp() },
      action_cb: { _, target, action in
        let view = target.tag == GHOSTTY_TARGET_SURFACE ? TerminalView.from(target.target.surface) : nil
        return Thread.isMainThread ? Engine.shared.onAction(view, action) : Engine.shared.pass(on: action, view)
      },
      read_clipboard_cb: { Clipboard.read($0, $1, $2, $3, $4, $5) },
      confirm_read_clipboard_cb: { Clipboard.confirm($0, $1, $2, $3) },
      write_clipboard_cb: { Clipboard.write($0, $1, $2, $3, $4) },
      close_surface_cb: { data, running in TerminalView.from(data: data)?.askedToClose(running: running) }
    )
    app = ghostty_app_new(&runtime, config.raw)
    setColors()
    ghostty_app_set_focus(app, NSApp.isActive)
    let center = NotificationCenter.default
    center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [app] _ in
      ghostty_app_set_focus(app, true)
    }
    center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [app] _ in
      ghostty_app_set_focus(app, false)
    }
    center.addObserver(forName: NSTextInputContext.keyboardSelectionDidChangeNotification, object: nil, queue: .main) { [app] _ in
      ghostty_app_keyboard_changed(app)
    }
  }

  /* Waking up */

  private static let waiting = OSAllocatedUnfairLock(initialState: (count: 0, isClosing: false))

  private static func wakeUp() {
    let (count, isClosing) = waiting.withLock { state in
      state.count += 1
      return state
    }
    if count == 1 {
      DispatchQueue.main.async {
        waiting.withLock { $0.count = 0 }
        ghostty_app_tick(shared.app)
      }
    } else if count > 30, !isClosing, !Thread.isMainThread {
      usleep(100)
    }
  }

  /* Closing */

  func free(_ surface: ghostty_surface_t) {
    let app = app!, lock = NSLock()
    var isDone = false
    DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.15) {
      while true {
        lock.lock()
        if isDone { return lock.unlock() }
        ghostty_app_tick(app)
        lock.unlock()
        usleep(500)
      }
    }
    Engine.waiting.withLock { $0.isClosing = true }
    ghostty_surface_free(surface)
    Engine.waiting.withLock { $0.isClosing = false }
    lock.lock()
    isDone = true
    lock.unlock()
  }

  private func pass(on action: ghostty_action_s, _ view: TerminalView?) -> Bool {
    guard let view else { return false }
    let news: TerminalView.News
    switch action.tag {
    case GHOSTTY_ACTION_SET_TITLE: news = .title(String(cString: action.action.set_title.title))
    case GHOSTTY_ACTION_PWD: news = .folder(String(cString: action.action.pwd.pwd))
    case GHOSTTY_ACTION_COMMAND_FINISHED: news = .commandEnd(Int(action.action.command_finished.exit_code))
    default: return false
    }
    DispatchQueue.main.async { [weak view] in if let view { view.onNews?(news) } }
    return true
  }

  func refresh() { ghostty_app_update_config(app, config.raw) }

  func reloadConfig() {
    config = Config()
    refresh()
    setColors()
  }

  private func setColors() {
    ghostty_app_set_color_scheme(app, Theme(config).isDark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT)
  }

  static var configFile: URL {
    let path = ghostty_config_open_path()
    defer { ghostty_string_free(path) }
    return URL(filePath: String(decoding: UnsafeRawBufferPointer(start: path.ptr, count: Int(path.len)), as: UTF8.self))
  }
}
