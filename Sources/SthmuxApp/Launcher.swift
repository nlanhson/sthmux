import AppKit
import GhosttyKit
import SthmuxCore

public final class Launcher: NSObject, NSApplicationDelegate {
  private var session: Session!
  private var lock: StateStore.Lock?

  public static func run() {
    let launcher = Launcher()
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.delegate = launcher
    NSApplication.shared.mainMenu = menu()
    withExtendedLifetime(launcher) { NSApplication.shared.run() }
  }

  public func applicationDidFinishLaunching(_ notification: Notification) {
    Engine.shared.start { [weak self] view, action in self?.session?.controller.handle(view, action) ?? false }
    let store = StateStore(folder: Launcher.folder)
    lock = store.lock(within: 1.5)
    guard lock != nil else { return stepAside() }
    session = Session(store: store, resources: Bundle.main.resourceURL)
    if Bundle.main.bundleIdentifier != nil { session.notifier = MacNotifier { [weak self] in self?.show($0) } }
    session.controller.window?.makeKeyAndOrderFront(nil)
    session.controller.render()
  }

  private func show(_ item: ItemID) {
    let window = session.controller.window
    NSApp.unhide(nil)
    NSApp.activate()
    if window?.isMiniaturized == true { window?.deminiaturize(nil) }
    window?.makeKeyAndOrderFront(nil)
    session.open(item)
  }

  private func stepAside() {
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
    others.first { $0 != .current }?.activate()
    NSApp.terminate(nil)
  }

  private static var folder: URL {
    ProcessInfo.processInfo.environment["STHMUX_STATE_DIR"].map { URL(filePath: $0) } ?? .applicationSupportDirectory.appending(path: "sthmux")
  }

  public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let session else { return .terminateNow }
    if let question = session.quitQuestion {
      let alert = NSAlert()
      alert.messageText = "Quit sthmux?"
      alert.informativeText = question
      alert.addButton(withTitle: "Quit")
      alert.addButton(withTitle: "Cancel")
      guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
    }
    session.leave()
    return .terminateNow
  }

  public func applicationWillTerminate(_ notification: Notification) { session?.leave() }

  public func applicationDidBecomeActive(_ notification: Notification) { session?.cameToFront() }

  public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
  public func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
    session?.controller.window?.makeKeyAndOrderFront(nil)
    return false
  }

  private static func menu() -> NSMenu {
    let main = NSMenu()
    let add = { (title: String, items: [(String, Selector, String)?]) in
      let menu = NSMenu(title: title)
      for item in items {
        menu.addItem(item.map { NSMenuItem(title: $0.0, action: $0.1, keyEquivalent: $0.2) } ?? .separator())
      }
      let holder = NSMenuItem()
      holder.submenu = menu
      main.addItem(holder)
    }
    add("sthmux", [
      ("About sthmux", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""), nil,
      ("Hide sthmux", #selector(NSApplication.hide(_:)), "h"), ("Quit sthmux", #selector(NSApplication.terminate(_:)), "q"),
    ])
    add("Edit", [
      ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
      ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    add("Window", [("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
    return main
  }
}
