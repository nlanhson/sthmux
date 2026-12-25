import AppKit
import SthmuxCore

final class Session {
  let controller: WindowController
  private(set) var chats: [ItemID: ClaudeState] = [:]
  private var waiting: [ItemID: SavedState.Chat] = [:]
  private var texts: [ItemID: URL] = [:]
  private var commands: [ItemID: String] = [:]
  private var unread: Set<ItemID> = []
  private var line: [ItemID] = []
  private var banners: Set<ItemID> = []
  private var paused: Set<ItemID> = []
  private var aside: [ItemID: ClaudeState] = [:]
  private var turn: (items: [ItemID], start: Date) = ([], .distantPast)
  private var screens: [ItemID: String] = [:]
  private var sizes: [ItemID: Double] = [:]
  private var lastSize: Double?
  private var closed: [(tab: Closed, chats: [ItemID: SavedState.Chat])] = []
  private var link: ClaudeLink?
  private let store: StateStore
  private var saving: DispatchWorkItem?
  private var clock: Timer?
  private var isLeaving = false
  private var restored: Set<ItemID> = []
  var isFront: () -> Bool = { false }
  var notifier: Notifier?

  init(store: StateStore, resources: URL?) {
    self.store = store
    let saved = store.load()
    controller = WindowController(workspace: saved?.workspace ?? Workspace(folder: NSHomeDirectory()), frame: saved?.window)
    isFront = { [weak controller] in NSApp.isActive && controller?.window?.isKeyWindow == true }
    if let resources {
      let ghostty = ProcessInfo.processInfo.environment["GHOSTTY_RESOURCES_DIR"].map { URL(filePath: $0) } ?? resources.appending(path: "ghostty")
      link = ClaudeLink(bin: resources.appending(path: "bin"), shell: resources.appending(path: "shell"), ghostty: ghostty, folder: store.folder) { [weak self] in
        self?.receive($0, $1)
      }
    }
    if let saved {
      waiting = saved.chats
      sizes = saved.textSizes ?? [:]
      restored = Set(saved.workspace.items.keys)
      lastSize = sizes[saved.workspace.focusedItem.id]
      for item in saved.workspace.items.keys { texts[item] = store.textFile(for: item) }
    }
    connect()
    if let saved {
      controller.sideWidth = saved.sideWidth ?? SidePanel.usual
      controller.sideOpen = saved.sideOpen
    }
    clock = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.saveNextText(at: Date()) }
    clock?.tolerance = 1
  }

  private func connect() {
    controller.dots = { [weak self] in self?.dot(for: $0) ?? .none }
    controller.titles = { [weak self] in self?.title(of: $0) }
    controller.makeTerminal = { [weak self] in self?.terminal(for: $0) ?? TerminalView(item: $0.id, folder: $0.folder, environment: [:], firstInput: nil, textSize: nil) }
    controller.onKey = { [weak self] in self?.look() }
    controller.onRead = { [weak self] in self?.changedFile($0) }
    controller.onZoom = { [weak self] in self?.zoomed($0, $1) }
    controller.onCommandEnd = { [weak self] in self?.commandEnded($0, $1) }
    controller.onChange = { [weak self] in self?.changed() }
    controller.onClose = { [weak self] in self?.remember($0) }
    controller.reopen = { [weak self] in self?.lastClosed() }
    controller.nextWaiting = { [weak self] in self?.line.first }
  }

  private func terminal(for item: Item) -> TerminalView {
    let chat = waiting[item.id], text = texts.removeValue(forKey: item.id)
    if sizes[item.id] == nil, !restored.contains(item.id) { sizes[item.id] = lastSize }
    var environment = link?.environment(for: item.id, replay: chat == nil ? text : nil) ?? [:]
    let typed = chat.map { Launch.typed($0.launch.resumeLine(sessionID: $0.sessionID)) }
    environment["STHMUX_RESUME"] = typed?.variable
    return TerminalView(item: item.id, folder: item.folder,
                        environment: environment,
                        firstInput: typed?.input,
                        textSize: sizes[item.id])
  }

  private func zoomed(_ item: ItemID, _ size: Double) {
    sizes[item] = size == Engine.shared.config.textSize ? nil : size
    lastSize = sizes[controller.workspace.focusedItem.id]
    saveSoon()
  }

  /* Claude */

  func receive(_ item: ItemID, _ event: ClaudeEvent) {
    guard controller.workspace.items[item] != nil, !isLeaving else { return }
    let seen = isHere(item)
    var chat = chats[item] ?? ClaudeState()
    chat.apply(event, seen: seen)
    switch event {
    case .started: aside[item] = paused.remove(item).flatMap { _ in chats[item] }
    case .exited:
      paused.remove(item)
      if let old = aside.removeValue(forKey: item) {
        chat = old
        paused.insert(item)
      }
    case .hook: break
    }
    if case .started(let launch) = event {
      notifier?.prepare()
      waiting[item] = nil
      commands[item] = (controller.views[item] as? TerminalView)?.title
      controller.change { $0.setFolder(launch.folder, of: item) }
    }
    guard chat != chats[item] else { return }
    let before = chats[item]?.need
    chats[item] = chat
    controller.render()
    saveSoon()
    settle()
    if let need = chat.need, need != before { call(item, need) }
  }

  private func commandEnded(_ item: ItemID, _ code: Int) {
    guard chats[item]?.launch != nil else { return }
    if (145...150).contains(code) { paused.insert(item) }
    if !paused.contains(item) { receive(item, .exited) }
  }

  func cameToFront() { look() }

  /* Calling you */

  func open(_ item: ItemID) {
    controller.change { $0.select(item) }
    look()
  }

  private func isHere(_ item: ItemID) -> Bool { isFront() && controller.workspace.focusedItem.id == item }

  private func call(_ item: ItemID, _ need: Need) {
    if !line.contains(item) { line.append(item) }
    guard !isHere(item), let side = controller.workspace.location(of: item)?.side else { return }
    let name = controller.workspace.name(of: side), title = controller.title(of: item)
    banners.insert(item)
    notifier?.send(Banner(item: item, title: name, subtitle: title == name ? "" : title,
                          body: need == .question ? "Claude has a question" : "Claude is done"))
  }

  private func settle() {
    line.removeAll { chats[$0]?.need == nil }
    takeBack(banners.filter { chats[$0]?.need == nil || isHere($0) })
  }

  private func takeBack(_ old: Set<ItemID>) {
    guard !old.isEmpty else { return }
    banners.subtract(old)
    notifier?.withdraw(old)
  }

  private func look() {
    defer { settle() }
    let item = controller.workspace.focusedItem.id
    guard isFront(), chats[item]?.status == .done || unread.contains(item) else { return }
    chats[item]?.markSeen()
    unread.remove(item)
    controller.render()
  }

  private func changedFile(_ item: ItemID) {
    unread.insert(item)
    look()
    controller.render()
  }

  private func readerDot(_ item: ItemID, _ path: String) -> Dot {
    let real = { URL(filePath: $0).resolvingSymlinksInPath().path }, file = real(path)
    if chats.values.contains(where: { $0.status == .working && $0.files.contains { real($0) == file } }) { return .working }
    return unread.contains(item) ? .done : .idle
  }

  private func dot(for item: ItemID) -> Dot {
    if case .reader(let path) = controller.workspace.items[item]?.kind { return readerDot(item, path) }
    return switch chats[item]?.status ?? .none {
    case .none: .none
    case .idle: .idle
    case .working: .working
    case .done: .done
    }
  }

  private func title(of item: ItemID) -> String? {
    guard let chat = chats[item], chat.status != .none, let title = (controller.views[item] as? TerminalView)?.title else { return nil }
    return title == commands[item] ? nil : title
  }

  var quitQuestion: String? {
    let working = chats.values.filter(\.isBusy).count, open = chats.values.filter { $0.launch != nil && !$0.isBusy }.count
    let programs = controller.views.filter { item, view in
      chats[item]?.launch == nil && (view as? TerminalView)?.hasRunningProcess == true
    }.count
    let tabs = { (count: Int) in count == 1 ? "1 tab" : "\(count) tabs" }
    let lines = [
      working == 0 ? nil : "Claude is working in \(tabs(working)).",
      open == 0 ? nil : "Claude is open in \(tabs(open)).",
      programs == 0 ? nil : programs == 1 ? "A program is running in 1 tab." : "Programs are running in \(tabs(programs)).",
    ].compactMap { $0 }
    return lines.isEmpty ? nil : (lines + ["Quitting stops this. Your tabs and chats come back when you open sthmux again."]).joined(separator: " ")
  }

  /* Saving */

  private func changed() {
    guard !isLeaving else { return }
    let items = controller.workspace.items
    chats = chats.filter { items[$0.key] != nil }
    waiting = waiting.filter { items[$0.key] != nil }
    unread = unread.filter { items[$0] != nil }
    aside = aside.filter { items[$0.key] != nil }
    commands = commands.filter { items[$0.key] != nil }
    if items[controller.workspace.focusedItem.id]?.isReader == false { lastSize = sizes[controller.workspace.focusedItem.id] }
    look()
    saveSoon()
  }

  private func chatToSave(_ item: ItemID) -> SavedState.Chat? {
    guard let chat = chats[item], let launch = chat.launch else { return waiting[item] }
    let id = chat.sessionID == nil ? launch.resumedID : chat.hasPrompt ? chat.sessionID : nil
    return .init(sessionID: id, launch: launch)
  }

  private func saveSoon() {
    saving?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.save() }
    saving = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
  }

  private func save() {
    guard !isLeaving, let window = controller.window else { return }
    let kept = controller.workspace.items.keys.reduce(into: [:]) { $0[$1] = chatToSave($1) }
    try? store.save(SavedState(workspace: controller.workspace, window: controller.normalFrame ?? window.frame, sideOpen: controller.sideOpen, chats: kept,
                              textSizes: sizes.filter { controller.workspace.items[$0.key] != nil }, sideWidth: controller.sideWidth))
  }

  private func saveText(_ item: ItemID) {
    guard let view = controller.views[item] as? TerminalView, view.isSettled, view.isUsed || view.hasRunningProcess, chatToSave(item) == nil else { return }
    try? store.saveText(view.readStyledText(), for: item)
  }

  private func saveLastTexts(_ items: [ItemID]) {
    let open = items.filter { chatToSave($0) == nil }.compactMap { controller.views[$0] as? TerminalView }
    if open.map({ $0.leaveFullScreen() }).contains(true) { usleep(30_000) }
    items.forEach(saveText)
  }

  func saveNextText(at now: Date) {
    if turn.items.isEmpty {
      guard now.timeIntervalSince(turn.start) >= 60 else { return }
      turn = (Array(controller.views.keys), now)
      dropTexts()
    }
    while let item = turn.items.popLast() {
      guard let screen = (controller.views[item] as? TerminalView)?.readScreen(), screen != screens[item] else { continue }
      screens[item] = screen
      return saveText(item)
    }
  }

  private func dropTexts() {
    screens = screens.filter { controller.views[$0.key] != nil }
    store.removeTexts(except: Set(controller.workspace.items.keys).union(closed.flatMap { $0.tab.items.map(\.id) }))
  }

  func leave() {
    guard !isLeaving else { return }
    saving?.cancel()
    saveLastTexts(Array(controller.views.keys))
    dropTexts()
    save()
    link?.close()
    takeBack(banners)
    isLeaving = true
  }

  /* Closed tabs */

  private func remember(_ tab: Closed) {
    let ids = tab.items.map(\.id)
    saveLastTexts(ids)
    closed.append((tab, ids.reduce(into: [:]) { $0[$1] = chatToSave($1) }))
    if closed.count > 20 { closed.removeFirst() }
  }

  private func lastClosed() -> Closed? {
    guard let last = closed.popLast() else { return nil }
    waiting.merge(last.chats) { $1 }
    for item in last.tab.items { texts[item.id] = store.textFile(for: item.id) }
    return last.tab
  }
}
