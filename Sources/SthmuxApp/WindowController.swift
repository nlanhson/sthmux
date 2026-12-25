import AppKit
import GhosttyKit
import SthmuxCore

final class WindowController: NSWindowController, NSWindowDelegate {
  private(set) var workspace: Workspace
  private(set) var views: [ItemID: NSView] = [:]
  private(set) var theme = Theme(Engine.shared.config)
  let side = SideList(frame: .zero)
  let stage = StageView(frame: .zero)
  private let root = RootView()
  private var zoomed = false
  private var isSyncing = false
  private lazy var readerKeys = ReaderKeys(Engine.shared.config)
  private(set) var normalFrame: CGRect?
  private(set) var finds: [ItemID: FindBar] = [:]
  private(set) lazy var drag = DragController(self)

  var dots: (ItemID) -> Dot = { _ in .none }
  var titles: (ItemID) -> String? = { _ in nil }
  var makeTerminal: (Item) -> TerminalView = {
    TerminalView(item: $0.id, folder: $0.folder, environment: [:], firstInput: nil, textSize: nil)
  }
  var openOutside: (URL) -> Void = { NSWorkspace.shared.open($0) }
  var reveal: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
  var onRead: (ItemID) -> Void = { _ in }
  var onZoom: (ItemID, Double) -> Void = { _, _ in }
  var onCommandEnd: (ItemID, Int) -> Void = { _, _ in }
  var onChange: () -> Void = {}
  var onKey: () -> Void = {}
  var onClose: (Closed) -> Void = { _ in }
  var reopen: () -> Closed? = { nil }
  var nextWaiting: () -> ItemID? = { nil }

  var sideOpen = true { didSet { root.sideOpen = sideOpen } }
  var sideWidth = SidePanel.usual { didSet { root.sideWidth = sideWidth } }
  private var widthBefore = SidePanel.usual
  private var willRender = false
  private var willReload = false
  private var needsSaving = false

  init(workspace: Workspace, frame: CGRect?) {
    self.workspace = workspace
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 700),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    super.init(window: window)
    window.title = "sthmux"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isOpaque = false
    window.backgroundColor = theme.window
    window.minSize = WindowPlace.least
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.collectionBehavior = [.fullScreenPrimary]
    window.delegate = self
    window.contentView = root
    root.set(side: side, stage: stage)
    window.center()
    if let place = frame.flatMap({ WindowPlace.usable($0, on: NSScreen.screens.map(\.visibleFrame)) }) { window.setFrame(place, display: false) }
    connect()
    applyTheme()
  }

  required init?(coder: NSCoder) { fatalError() }

  func windowDidBecomeKey(_ notification: Notification) { onKey() }

  private func connect() {
    side.onPress = { [weak self] side, event in
      self?.press(.side(side), event) {
        guard let self, let index = self.workspace.sides.firstIndex(where: { $0.id == side }) else { return }
        self.change { $0.selectSide(at: index) }
      }
    }
    root.onPullStart = { [weak self] in self.map { $0.widthBefore = $0.sideWidth } }
    root.onPull = { [weak self] in self?.pullSide(to: $0) }
    side.onMiddle = { [weak self] in self?.closeSide($0) }
    side.onRename = { [weak self] side, name in self?.change { $0.rename(side, to: name) } }
    side.onRenameEnd = { [weak self] in DispatchQueue.main.async { self?.focusContent() } }
    stage.onDivider = { [weak self] split, point in
      guard let self else { return }
      self.change { $0.moveDivider(split, to: point, in: self.stage.bounds) }
    }
    stage.onResize = { [weak self] in self?.render() }
  }

  func applyTheme() {
    theme = Theme(Engine.shared.config)
    window?.backgroundColor = theme.window
    window?.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
    (root.theme, side.theme, stage.theme) = (theme, theme, theme)
    views.values.forEach { ($0 as? ReaderView)?.theme = theme }
    finds.values.forEach { $0.theme = theme }
    if let window { ghostty_set_window_background_blur(Engine.shared.app, Unmanaged.passUnretained(window).toOpaque()) }
  }

  /* Changing */

  func change(entering edge: Edge? = nil, moved: PaneID? = nil, _ edit: (inout Workspace) -> Void) {
    let before = workspace
    edit(&workspace)
    guard workspace != before else { return render() }
    if workspace.activeSide.tree != before.activeSide.tree || workspace.activeSide.focus != before.activeSide.focus { zoomed = false }
    render(entering: edge, moved: moved, before: before)
    onChange()
  }

  private func press(_ cargo: Cargo, _ event: NSEvent?, click: @escaping () -> Void) {
    if isRenaming { window?.makeFirstResponder(nil) }
    if let event { drag.begin(cargo, with: event, click: click) } else { click() }
  }

  func move(_ cargo: Cargo, to drop: Drop) {
    var edge: Edge?, pane: PaneID?
    if case .edge(_, let side) = drop { edge = side }
    if case .pane(let moved) = cargo { pane = moved }
    change(entering: edge, moved: pane) { $0.move(cargo, to: drop) }
  }

  func endZoom() {
    guard zoomed else { return }
    zoomed = false
    render()
    onChange()
  }

  func fade(_ cargo: Cargo?) {
    var item: ItemID?, pane: PaneID?, tab: SideID?
    switch cargo {
    case .item(let id): item = id
    case .pane(let id): pane = id
    case .side(let id): tab = id
    case nil: break
    }
    side.fade(tab)
    for (id, view) in stage.panes {
      view.bar.fade(item)
      view.isFaded = id == pane
    }
  }

  func label(for cargo: Cargo) -> (text: String, dot: Dot) {
    switch cargo {
    case .item(let id): return (title(of: id), dots(id))
    case .pane(let id):
      guard let item = workspace.panes[id]?.selected else { return ("", .none) }
      return (title(of: item), dots(item))
    case .side(let id): return (workspace.name(of: id), dot(for: id))
    }
  }

  /* Drawing */

  private var frames: [PaneID: CGRect] { zoomed ? [workspace.activeSide.focus: stage.bounds] : workspace.frames(in: stage.bounds) }

  func render(entering edge: Edge? = nil, moved: PaneID? = nil, before: Workspace? = nil) {
    guard stage.bounds.width > 0, !isSyncing else { return }
    syncViews()
    let current = workspace.activeSide
    side.rows = workspace.sides.map { tab in
      .init(side: tab.id, name: workspace.name(of: tab.id), dot: dot(for: tab.id), selected: tab.id == current.id, isRenamed: tab.customName != nil)
    }
    let frames = frames
    var starts: [PaneID: CGRect] = [:]
    if let edge, let before, before.active == current.id {
      let old = before.frames(in: stage.bounds)
      let fresh = frames.filter { old[$0.key] == nil || $0.key == moved }
      let area = fresh.values.reduce(CGRect.null) { $0.union($1) }
      starts = fresh.mapValues { WindowController.collapsed($0, area, edge) }
      for (id, frame) in frames where fresh[id] == nil {
        if let now = stage.panes[id]?.current, now != frame, now.contains(frame) { starts[id] = now }
      }
    }
    for id in frames.keys { fill(stage.view(for: id), alone: frames.count == 1) }
    stage.arrange(frames, dividers: zoomed ? [] : workspace.dividers(in: stage.bounds), starts: starts)
    let shown = Set(frames.keys.compactMap { workspace.panes[$0]?.selected })
    for (item, view) in views {
      if !shown.contains(item) { view.removeFromSuperview() }
      (view as? TerminalView)?.show(shown.contains(item) && window?.occlusionState.contains(.visible) == true)
    }
    focusContent()
  }

  private func fill(_ view: PaneView, alone: Bool) {
    guard let pane = workspace.panes[view.pane], let content = views[pane.selected] else { return }
    let focused = workspace.activeSide.focus == pane.id, reader = workspace.items[pane.selected]?.isReader == true
    view.bar.tabs = pane.items.map {
      .init(item: $0, title: title(of: $0), hint: hint(of: $0), dot: dots($0), selected: $0 == pane.selected, isRenamed: workspace.items[$0]?.customName != nil)
    }
    view.bar.isFocused = focused
    view.bar.showsPencil = reader
    view.bar.onEdit = { [weak self] in
      if case .reader(let path) = self?.workspace.items[pane.selected]?.kind { self?.openOutside(URL(filePath: path)) }
    }
    view.bar.onMiddle = { [weak self] in self?.close($0, asking: self?.isRunning($0) == true) }
    view.bar.onRename = { [weak self] item, name in self?.change { $0.rename(item: item, to: name) } }
    view.bar.onRenameEnd = side.onRenameEnd
    view.bar.onPress = { [weak self] item, event in self?.pressBar(pane.id, item, event) }
    view.isDimmed = !focused && !reader && !alone
    view.hasOutline = !reader && dots(pane.selected) == .done
    view.show(content)
    view.show(find: finds[pane.selected])
  }

  private func pressBar(_ pane: PaneID, _ item: ItemID?, _ event: NSEvent?) {
    press(item.map(Cargo.item) ?? .pane(pane), event) { [weak self] in
      self?.change { if let item { $0.select(item) } else { $0.focus(pane) } }
    }
  }

  private static func collapsed(_ frame: CGRect, _ area: CGRect, _ edge: Edge) -> CGRect {
    switch edge {
    case .left: CGRect(x: area.minX, y: frame.minY, width: 0, height: frame.height)
    case .right: CGRect(x: area.maxX, y: frame.minY, width: 0, height: frame.height)
    case .top: CGRect(x: frame.minX, y: area.minY, width: frame.width, height: 0)
    case .bottom: CGRect(x: frame.minX, y: area.maxY, width: frame.width, height: 0)
    }
  }

  func title(of item: ItemID) -> String {
    if let name = workspace.items[item]?.customName { return name }
    if let title = titles(item), !title.isEmpty { return title }
    switch workspace.items[item]?.kind {
    case .terminal(let folder): return Workspace.shortName(folder)
    case .reader(let path): return (path as NSString).lastPathComponent
    case nil: return ""
    }
  }

  func hint(of item: ItemID) -> String {
    guard let kind = workspace.items[item]?.kind else { return "" }
    let path = switch kind {
    case .terminal(let folder): folder
    case .reader(let path): path
    }
    return [titles(item), (path as NSString).abbreviatingWithTildeInPath].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
  }

  func dot(for side: SideID) -> Dot {
    let all = workspace.items(in: side).filter { workspace.items[$0]?.isReader == false }.map(dots)
    return all.contains(.done) ? .done : all.contains(.working) ? .working : .idle
  }

  private func syncViews() {
    isSyncing = true
    defer { isSyncing = false }
    for (id, view) in views where workspace.items[id] == nil {
      view.removeFromSuperview()
      (view as? TerminalView)?.shutDown()
      views[id] = nil
      finds[id] = nil
    }
    for (id, item) in workspace.items where views[id] == nil {
      let view = make(item)
      if let size = workspace.size(of: id, in: stage.bounds) {
        view.setFrameSize(NSSize(width: size.width, height: max(1, size.height - PaneBar.height)))
      }
      views[id] = view
    }
  }

  private func make(_ item: Item) -> NSView {
    if case .reader(let path) = item.kind { return makeReader(item.id, path) }
    let view = makeTerminal(item)
    view.onFocus = { [weak self] in
      guard let self, self.workspace.focusedItem.id != item.id else { return }
      self.change { $0.select(item.id) }
    }
    view.onClosed = { [weak self] in self?.close(item.id, asking: $0) }
    view.onNews = { [weak self, weak view] news in if let view { self?.hear(news, from: view) } }
    view.onWord = { [weak self] word in
      guard let self, let folder = self.workspace.items[item.id]?.folder, case .read = LinkTarget(word, folder: folder) else { return }
      self.follow(word, from: item.id)
    }
    view.onOwnKey = { [weak self] event in
      guard let key = event.charactersIgnoringModifiers?.lowercased(),
            let command = Actions.ownCommand(key: key, modifiers: event.modifierFlags) else { return false }
      self?.run(command)
      return true
    }
    return view
  }

  private func makeReader(_ item: ItemID, _ path: String) -> ReaderView {
    let view = ReaderView(item: item, path: path)
    view.onFocus = { [weak self] in
      guard let self, self.workspace.focusedItem.id != item else { return }
      self.change { $0.select(item) }
    }
    view.onChange = { [weak self, weak view] in
      if let bar = self?.finds[item] { view?.find(bar.text, step: 0) }
      self?.onRead(item)
    }
    view.onCount = { [weak self] selected, total in
      self?.finds[item]?.selected = selected
      self?.finds[item]?.total = total
    }
    view.onLink = { [weak self] in self?.follow($0, from: item) }
    view.onKey = { [weak self] event in
      guard let self, let command = self.readerKeys.command(for: event) else { return false }
      self.run(command)
      return true
    }
    return view
  }

  func follow(_ link: String, from item: ItemID) {
    guard let folder = workspace.items[item]?.folder else { return }
    switch LinkTarget(link, folder: folder) {
    case .open(let url): openOutside(url)
    case .reveal(let url): reveal(url)
    case .read(let path):
      endZoom()
      change(entering: .right) { $0.read(path, from: item) }
    case .none: break
    }
  }

  /* Find */

  private func openFind(_ item: ItemID, _ text: String?) {
    let bar = finds[item] ?? makeFind(item)
    finds[item] = bar
    change { $0.select(item) }
    bar.start(text)
  }

  private func makeFind(_ item: ItemID) -> FindBar {
    let bar = FindBar()
    bar.theme = theme
    bar.onText = { [weak self] text in
      if let reader = self?.views[item] as? ReaderView { reader.find(text, step: nil) } else { self?.tell(item, "search:" + text) }
    }
    bar.onStep = { [weak self] in self?.step(item, $0) }
    bar.onEnd = { [weak self] in self?.endFind(item) }
    bar.onFocus = { [weak self] in
      guard let self, self.workspace.focusedItem.id != item else { return }
      self.change { $0.select(item) }
    }
    bar.onKey = { [weak self] event in
      guard let self, let command = self.readerKeys.command(for: event) else { return false }
      self.run(command)
      return true
    }
    return bar
  }

  @discardableResult
  private func tell(_ item: ItemID, _ binding: String) -> Bool { (views[item] as? TerminalView)?.perform(binding) ?? false }

  private func step(_ item: ItemID, _ step: Int) {
    guard let bar = finds[item] else { return openFind(item, nil) }
    if let reader = views[item] as? ReaderView { return reader.find(bar.text, step: step) }
    tell(item, step > 0 ? "navigate_search:next" : "navigate_search:previous")
  }

  private func endFind(_ item: ItemID) {
    if let reader = views[item] as? ReaderView { reader.find("", step: nil) } else { tell(item, "end_search") }
    dropFind(item)
  }

  private func dropFind(_ item: ItemID) {
    guard finds.removeValue(forKey: item) != nil else { return }
    render()
  }

  private func find(_ command: Command) {
    let item = workspace.focusedItem.id
    switch command {
    case .find: if !tell(item, "start_search") { openFind(item, nil) }
    case .findStep(let count): step(item, count)
    case .findEnd: endFind(item)
    case .findSelection:
      if let reader = views[item] as? ReaderView {
        reader.selection { [weak self] in self?.openFind(item, $0) }
      } else {
        tell(item, "search_selection")
      }
    default: break
    }
  }

  private var isRenaming: Bool { side.isEditing || stage.panes.values.contains { $0.bar.isEditing } }

  func focusContent() {
    guard !isRenaming, let window, let view = views[workspace.focusedItem.id], view.window === window else { return }
    if let current = window.firstResponder as? NSView {
      if current.isDescendant(of: view) { return }
      if let bar = finds[workspace.focusedItem.id], current.isDescendant(of: bar) { return }
    }
    window.makeFirstResponder((view as? ReaderView)?.web ?? view)
  }

  /* Commands */

  private func hear(_ news: TerminalView.News, from view: TerminalView) {
    switch news {
    case .title(let title):
      view.title = TerminalView.cleanTitle(title)
      renderSoon()
    case .folder(let folder):
      view.hasPrompted = true
      guard workspace.items[view.item]?.folder != folder else { return }
      workspace.setFolder(folder, of: view.item)
      renderSoon(saving: true)
    case .commandEnd(let code):
      view.isUsed = true
      onCommandEnd(view.item, code)
    }
  }

  private func reloadSoon() {
    guard !willReload else { return }
    willReload = true
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      willReload = false
      Engine.shared.reloadConfig()
      readerKeys = ReaderKeys(Engine.shared.config)
      applyTheme()
      render()
    }
  }

  private func renderSoon(saving: Bool = false) {
    needsSaving = needsSaving || saving
    guard !willRender else { return }
    willRender = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
      guard let self else { return }
      let saving = self.needsSaving
      (self.willRender, self.needsSaving) = (false, false)
      self.render()
      if saving { self.onChange() }
    }
  }

  func handle(_ view: TerminalView?, _ action: ghostty_action_s) -> Bool {
    if action.tag == GHOSTTY_ACTION_RELOAD_CONFIG, action.action.reload_config.soft {
      let isApp = view == nil
      DispatchQueue.main.async { [weak view] in if isApp { Engine.shared.refresh() } else { view?.refresh() } }
      return true
    }
    if let command = Actions.command(for: action) {
      DispatchQueue.main.async { self.run(command) }
      return true
    }
    guard let view else { return false }
    let detail = action.action
    switch action.tag {
    case GHOSTTY_ACTION_SET_TITLE:
      hear(.title(String(cString: detail.set_title.title)), from: view)
    case GHOSTTY_ACTION_COMMAND_FINISHED: hear(.commandEnd(Int(detail.command_finished.exit_code)), from: view)
    case GHOSTTY_ACTION_PWD: hear(.folder(String(cString: detail.pwd.pwd)), from: view)
    case GHOSTTY_ACTION_START_SEARCH:
      let text = detail.start_search.needle.map { String(cString: $0) }
      DispatchQueue.main.async { self.openFind(view.item, text) }
    case GHOSTTY_ACTION_END_SEARCH: DispatchQueue.main.async { self.dropFind(view.item) }
    case GHOSTTY_ACTION_SEARCH_TOTAL: finds[view.item]?.total = detail.search_total.total < 0 ? nil : Int(detail.search_total.total)
    case GHOSTTY_ACTION_SEARCH_SELECTED:
      finds[view.item]?.selected = detail.search_selected.selected < 0 ? nil : Int(detail.search_selected.selected)
    case GHOSTTY_ACTION_OPEN_URL:
      let link = String(decoding: UnsafeRawBufferPointer(start: detail.open_url.url, count: Int(detail.open_url.len)), as: UTF8.self)
      view.hasOpened = true
      DispatchQueue.main.async { self.follow(link, from: view.item) }
    case GHOSTTY_ACTION_MOUSE_SHAPE: view.setCursor(detail.mouse_shape)
    case GHOSTTY_ACTION_MOUSE_VISIBILITY: NSCursor.setHiddenUntilMouseMoves(detail.mouse_visibility == GHOSTTY_MOUSE_HIDDEN)
    case GHOSTTY_ACTION_CELL_SIZE:
      view.cellSize = view.convertFromBacking(NSSize(width: Double(detail.cell_size.width), height: Double(detail.cell_size.height)))
      if let size = view.newTextSize() { onZoom(view.item, size) }
    default: return false
    }
    return true
  }

  func run(_ command: Command) {
    let folder = workspace.focusedItem.folder
    let terminal = Item.Kind.terminal(folder: FileManager.default.fileExists(atPath: folder) ? folder : NSHomeDirectory())
    switch command {
    case .newItem: change { $0.addItem(terminal, to: $0.focusedPane.id) }
    case .newSide: change { $0.addSide(terminal) }
    case .split(let edge): change(entering: edge) { $0.split($0.focusedPane.id, edge, terminal) }
    case .closeItem: close(workspace.focusedItem.id, asking: isRunning(workspace.focusedItem.id))
    case .closeSide: closeSide(workspace.active)
    case .side(let index): change { $0.selectSide(at: index) }
    case .item(let index): change { $0.selectItem(at: index) }
    case .nextItem: change { $0.cycleItem(by: 1) }
    case .previousItem: change { $0.cycleItem(by: -1) }
    case .focus(let edge): change { $0.focusNeighbor(edge) }
    case .nextPane: change { $0.cyclePane(by: 1) }
    case .previousPane: change { $0.cyclePane(by: -1) }
    case .equalize: change { $0.equalize() }
    case .resize(let edge, let points): change { $0.resize(edge, by: CGFloat(points), in: stage.bounds) }
    case .zoom:
      zoomed = !zoomed && workspace.frames(in: stage.bounds).count > 1
      render()
      onChange()
    case .find, .findStep, .findSelection, .findEnd: find(command)
    case .reopen: if let closed = reopen() { change { $0.reopen(closed) } }
    case .fullScreen: window?.toggleFullScreen(nil)
    case .openConfig: openConfig()
    case .reloadConfig: reloadSoon()
    case .toggleSide:
      toggleSide()
    case .nextWaiting: if let item = nextWaiting() { change { $0.select(item) } }
    case .quit: RunLoop.main.perform { NSApp.terminate(nil) }
    }
  }

  private func toggleSide() {
    sideOpen.toggle()
    root.slide(stage)
    onChange()
  }

  private func pullSide(to x: CGFloat) {
    if let width = SidePanel.width(at: x, room: root.bounds.width) {
      sideWidth = width
      sideOpen ? onChange() : toggleSide()
    } else if sideOpen {
      toggleSide()
      sideWidth = widthBefore
    }
  }

  private func openConfig() {
    let file = Config.ownFile.flatMap { Config.ready($0, from: Config.defaults) } ?? Engine.configFile
    let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText)
    if let editor { NSWorkspace.shared.open([file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration()) }
  }

  /* Closing */

  private func isRunning(_ item: ItemID) -> Bool { (views[item] as? TerminalView)?.hasRunningProcess ?? false }

  func close(_ item: ItemID, asking: Bool) {
    confirm(asking, "Close this tab?") { [weak self] in
      self?.change { if let closed = $0.close(item) { self?.onClose(closed) } }
    }
  }

  private func closeSide(_ id: SideID) {
    confirm(workspace.items(in: id).contains(where: isRunning), "Close \"\(workspace.name(of: id))\"?") { [weak self] in
      self?.change { if let closed = $0.closeSide(id) { self?.onClose(closed) } }
    }
  }

  private func confirm(_ needed: Bool, _ question: String, _ action: @escaping () -> Void) {
    guard needed, let window else { return action() }
    let alert = NSAlert()
    alert.messageText = question
    alert.informativeText = "Something is still running in it."
    alert.addButton(withTitle: "Close")
    alert.addButton(withTitle: "Cancel")
    alert.beginSheetModal(for: window) { if $0 == .alertFirstButtonReturn { action() } }
  }

  /* Window */

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }

  func windowDidChangeOcclusionState(_ notification: Notification) { render() }
  func windowDidMove(_ notification: Notification) { keepFrame() }
  func windowDidResize(_ notification: Notification) { keepFrame() }

  private func keepFrame() {
    guard let window, !window.styleMask.contains(.fullScreen) else { return }
    normalFrame = window.frame
    onChange()
  }
}

private final class RootView: NSView {
  private var side: NSView!
  private var stage: NSView!
  private let strip = StripView()
  private var slides = 0
  private var isSliding: Bool { slides > 0 }
  private let handle = SideHandle()
  var sideOpen = true { didSet { needsLayout = true } }
  var sideWidth = SidePanel.usual { didSet { if sideWidth != oldValue { place() } } }
  var onPullStart: (() -> Void)? { didSet { handle.onStart = onPullStart } }
  var onPull: ((CGFloat) -> Void)? { didSet { handle.onPull = onPull } }
  var theme = Theme(Engine.shared.config) { didSet { strip.theme = theme } }

  func set(side: NSView, stage: NSView) {
    (self.side, self.stage) = (side, stage)
    [stage, side, strip, handle].forEach(addSubview)
    handle.onEnd = { [weak self] in self?.place() }
  }

  override var isFlipped: Bool { true }

  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    place()
  }

  override func layout() {
    super.layout()
    place()
  }

  private var parts: (strip: NSRect, side: NSRect, stage: NSRect) {
    let top = min(28, window.map { $0.frame.height - $0.contentLayoutRect.maxY } ?? 28)
    let width = SidePanel.fit(sideWidth, room: bounds.width)
    let left = sideOpen ? width : 0, height = max(0, bounds.height - top)
    return (NSRect(x: 0, y: 0, width: bounds.width, height: top),
            NSRect(x: 0, y: top, width: isSliding && !sideOpen ? side.frame.width : width, height: height),
            NSRect(x: left, y: top, width: max(0, bounds.width - left), height: height))
  }

  private func place() {
    guard side != nil else { return }
    let parts = parts
    (strip.frame, side.frame, stage.frame) = (parts.strip, parts.side, parts.stage)
    side.isHidden = !sideOpen && !isSliding
    if !isSliding { Motion.stop(side) }
    handle.isHidden = !sideOpen && !handle.isPulling
    handle.place(NSRect(x: parts.stage.minX - 4, y: parts.stage.minY, width: 8, height: parts.stage.height), isWidest: SidePanel.fit(.infinity, room: bounds.width) == parts.stage.minX)
  }

  func slide(_ stage: StageView) {
    let old = stage.panes.mapValues { $0.current.offsetBy(dx: stage.frame.minX, dy: 0) }
    let oldEdge = side.isHidden ? 0 : Motion.current(side).maxX
    slides += 1
    place()
    let away = side.frame.offsetBy(dx: -side.frame.width, dy: 0)
    stage.slide(from: old.mapValues { $0.offsetBy(dx: -stage.frame.minX, dy: 0) })
    Motion.slide(side, from: away.offsetBy(dx: oldEdge, dy: 0), to: sideOpen ? side.frame : away)
    Motion.then { [weak self] in
      self?.slides -= 1
      self?.place()
    }
  }
}

private final class SideHandle: NSView {
  var onStart: (() -> Void)?
  var onPull: ((CGFloat) -> Void)?
  var onEnd: (() -> Void)?
  private(set) var isPulling = false
  private var grab: CGFloat = 0
  private var isWidest = false
  private var cursor: NSCursor { .columnResize(directions: isWidest ? .left : .all) }

  func place(_ frame: NSRect, isWidest: Bool) {
    guard frame != self.frame || isWidest != self.isWidest else { return }
    (self.frame, self.isWidest) = (frame, isWidest)
    window?.invalidateCursorRects(for: self)
  }

  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }

  private func x(_ event: NSEvent) -> CGFloat { superview?.convert(event.locationInWindow, from: nil).x ?? 0 }

  override func mouseDown(with event: NSEvent) {
    isPulling = true
    grab = x(event) - frame.midX
    onStart?()
  }

  override func mouseDragged(with event: NSEvent) {
    onPull?(x(event) - grab)
    cursor.set()
  }

  override func mouseUp(with event: NSEvent) {
    isPulling = false
    onEnd?()
  }
}

private final class StripView: NSView {
  var theme = Theme(Engine.shared.config) { didSet { needsDisplay = true } }
  override func draw(_ dirty: NSRect) {
    theme.back.setFill()
    bounds.fill(using: .copy)
    theme.line.setFill()
    NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill(using: .sourceOver)
  }
}
