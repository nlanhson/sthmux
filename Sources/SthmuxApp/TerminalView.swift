import AppKit
import Carbon
import GhosttyKit
import SthmuxCore

final class TerminalView: NSView {
  let item: ItemID
  private(set) var surface: ghostty_surface_t?
  var onFocus: (() -> Void)?
  var onClosed: ((_ running: Bool) -> Void)?
  var onOwnKey: ((NSEvent) -> Bool)?
  enum News { case title(String), folder(String), commandEnd(Int) }
  var onNews: ((News) -> Void)?
  var onWord: ((String) -> Void)?
  var hasOpened = false
  var hasPrompted = false
  var isUsed = false
  private var isShown: Bool?
  private(set) var textSize: Double?
  private let born = Date()
  private var pressed = NSPoint.zero
  var title = ""
  var cellSize = CGSize.zero

  private var marked = NSMutableAttributedString()
  private var typed: [String]?
  private var lead: UInt16?
  private var focused = false
  private var skipMouseUp = false
  static var isFront: (NSWindow) -> Bool = { NSApp.isActive && $0.isKeyWindow }
  private var cursor = NSCursor.iBeam
  private var lastEquivalent: TimeInterval?
  private var monitor: Any?

  let environment: [String: String]

  init(item: ItemID, folder: String, environment: [String: String], firstInput: String?, textSize: Double?) {
    self.item = item
    self.environment = environment
    self.textSize = textSize ?? Engine.shared.config.textSize
    super.init(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    var config = ghostty_surface_config_new()
    config.platform_tag = GHOSTTY_PLATFORM_MACOS
    config.platform = ghostty_platform_u(macos: ghostty_platform_macos_s(nsview: Unmanaged.passUnretained(self).toOpaque()))
    config.userdata = Unmanaged.passUnretained(self).toOpaque()
    config.scale_factor = Double(NSScreen.main?.backingScaleFactor ?? 2)
    let pairs = environment.map { (strdup($0.key)!, strdup($0.value)!) }
    defer { pairs.forEach { free($0.0); free($0.1) } }
    var variables = pairs.map { ghostty_env_var_s(key: $0.0, value: $0.1) }
    folder.withCString { folder in
      (firstInput ?? "").withCString { input in
        variables.withUnsafeMutableBufferPointer { variables in
          config.working_directory = folder
          config.env_vars = variables.baseAddress
          config.env_var_count = variables.count
          if firstInput != nil { config.initial_input = input }
          surface = ghostty_surface_new(Engine.shared.app, &config)
        }
      }
    }
    if let textSize { perform("set_font_size:\(textSize)") }
    registerForDraggedTypes([.fileURL, .string])
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyUp, .leftMouseDown]) { [weak self] event in
      guard let self else { return event }
      return self.early(event)
    }
  }

  required init?(coder: NSCoder) { fatalError() }
  deinit { shutDown() }

  func shutDown() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    if let surface { Engine.shared.free(surface) }
    surface = nil
  }

  static func from(_ surface: ghostty_surface_t?) -> TerminalView? { surface.flatMap { from(data: ghostty_surface_userdata($0)) } }
  static func from(data: UnsafeMutableRawPointer?) -> TerminalView? {
    data.map { Unmanaged<TerminalView>.fromOpaque($0).takeUnretainedValue() }
  }

  func askedToClose(running: Bool) { DispatchQueue.main.async { [weak self] in self?.onClosed?(running) } }

  var hasRunningProcess: Bool { surface.map(ghostty_surface_needs_confirm_quit) ?? false }

  @discardableResult
  func perform(_ binding: String) -> Bool {
    surface.map { ghostty_surface_binding_action($0, binding, UInt(binding.utf8.count)) } ?? false
  }

  private func wordUnderMouse() -> String? {
    guard let surface else { return nil }
    var text = ghostty_text_s()
    guard ghostty_surface_quicklook_word(surface, &text) else { return nil }
    defer { ghostty_surface_free_text(surface, &text) }
    return text.text.map { String(cString: $0) }
  }

  func newTextSize() -> Double? {
    guard let surface else { return nil }
    let size = Double(ghostty_surface_inherited_config(surface, GHOSTTY_SURFACE_CONTEXT_SPLIT).font_size)
    guard size > 0, size != textSize else { return nil }
    textSize = size
    return size
  }

  var hasDrawn: Bool { layer?.contents != nil }

  func whenDrawn(_ done: @escaping () -> Void) {
    let watch = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { [weak self] watch, _ in
      guard self?.hasDrawn != false else { return }
      CFRunLoopObserverInvalidate(watch)
      if self != nil { done() }
    }
    CFRunLoopAddObserver(CFRunLoopGetMain(), watch, .commonModes)
  }

  var isSettled: Bool { hasPrompted || born.timeIntervalSinceNow < -20 }

  func readScreen() -> String { read(GHOSTTY_POINT_VIEWPORT) }
  func readAllText() -> String { read(GHOSTTY_POINT_SCREEN) }

  func leaveFullScreen() -> Bool {
    guard let surface, hasRunningProcess else { return false }
    let name = ghostty_surface_tty_name(surface)
    defer { ghostty_string_free(name) }
    guard let start = name.ptr, name.len > 0 else { return false }
    let path = String(decoding: UnsafeRawBufferPointer(start: start, count: Int(name.len)), as: UTF8.self)
    let tty = open(path, O_WRONLY | O_NOCTTY | O_NONBLOCK | O_CLOEXEC)
    guard tty >= 0 else { return false }
    defer { close(tty) }
    let order = Array("\u{1B}[?47l".utf8)
    return write(tty, order, order.count) == order.count
  }

  func readStyledText() -> String {
    guard surface != nil, let path = Clipboard.catching({ perform("write_screen_file:copy,vt") }) else { return "" }
    let url = URL(filePath: path)
    guard url.lastPathComponent == "screen.txt" else { return "" }
    defer {
      unlink(path)
      rmdir(url.deletingLastPathComponent().path)
    }
    guard let file = try? FileHandle(forReadingFrom: url), let size = try? file.seekToEnd() else { return "" }
    let most: UInt64 = 2_000_000, start = size > most ? size - most : 0
    try? file.seek(toOffset: start)
    let data = (try? file.readToEnd()) ?? Data()
    let whole = start == 0 ? data[...] : data.drop { $0 != 10 }.dropFirst()
    return String(decoding: whole, as: UTF8.self)
  }

  private func read(_ part: ghostty_point_tag_e) -> String {
    guard let surface else { return "" }
    var text = ghostty_text_s()
    let all = ghostty_selection_s(
      top_left: ghostty_point_s(tag: part, coord: GHOSTTY_POINT_COORD_TOP_LEFT, x: 0, y: 0),
      bottom_right: ghostty_point_s(tag: part, coord: GHOSTTY_POINT_COORD_BOTTOM_RIGHT, x: 0, y: 0),
      rectangle: false)
    guard ghostty_surface_read_text(surface, all, &text) else { return "" }
    defer { ghostty_surface_free_text(surface, &text) }
    return String(cString: text.text)
  }

  static func cleanTitle(_ title: String) -> String {
    String(title.drop { !$0.isLetter && !$0.isNumber && !"~/#.\"'([".contains($0) })
  }

  static func quoted(_ path: String) -> String {
    let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "/._-+=:,@%"))
    if !path.isEmpty, path.unicodeScalars.allSatisfy(plain.contains) { return path }
    return "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /* Size and screen */

  override var acceptsFirstResponder: Bool { true }

  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    sendSize()
  }

  private func sendSize() {
    guard let surface, frame.width >= 1, frame.height >= 1 else { return }
    let size = convertToBacking(frame.size)
    ghostty_surface_set_size(surface, UInt32(size.width), UInt32(size.height))
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(self)
    guard let window, let surface else { return }
    let watch = { NotificationCenter.default.addObserver(self, selector: $0, name: $1, object: window) }
    watch(#selector(screenChanged), NSWindow.didChangeScreenNotification)
    watch(#selector(keyChanged), NSWindow.didBecomeKeyNotification)
    watch(#selector(keyChanged), NSWindow.didResignKeyNotification)
    ghostty_surface_set_color_scheme(surface, effectiveAppearance.isDark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT)
    screenChanged()
  }

  @objc private func keyChanged() { setFocused(window?.isKeyWindow == true && window?.firstResponder === self) }

  @objc private func screenChanged() {
    guard let surface, let screen = window?.screen else { return }
    let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32 ?? 0
    ghostty_surface_set_display_id(surface, id)
    viewDidChangeBackingProperties()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    guard let window, let surface else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer?.contentsScale = window.backingScaleFactor
    CATransaction.commit()
    ghostty_surface_set_content_scale(surface, window.backingScaleFactor, window.backingScaleFactor)
    sendSize()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    guard let surface else { return }
    ghostty_surface_set_color_scheme(surface, effectiveAppearance.isDark ? GHOSTTY_COLOR_SCHEME_DARK : GHOSTTY_COLOR_SCHEME_LIGHT)
  }

  func show(_ visible: Bool) {
    guard let surface, visible != isShown else { return }
    isShown = visible
    ghostty_surface_set_occlusion(surface, visible)
  }

  func refresh() { if let surface { ghostty_surface_update_config(surface, Engine.shared.config.raw) } }

  /* Focus */

  override func becomeFirstResponder() -> Bool {
    setFocused(window?.isKeyWindow ?? false)
    onFocus?()
    return true
  }

  override func resignFirstResponder() -> Bool {
    setFocused(false)
    return true
  }

  private func setFocused(_ value: Bool) {
    guard let surface, focused != value else { return }
    focused = value
    if !value { skipMouseUp = false }
    ghostty_surface_set_focus(surface, value)
  }

  private func early(_ event: NSEvent) -> NSEvent? {
    guard let window, event.window === window else { return event }
    if event.type == .keyUp {
      guard event.modifierFlags.contains(.command), focused else { return event }
      keyUp(with: event)
      return nil
    }
    guard let content = window.contentView,
          content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow) === self
    else { return event }
    skipMouseUp = false
    guard window.firstResponder !== self else { return event }
    let ready = Self.isFront(window)
    window.makeFirstResponder(self)
    skipMouseUp = ready
    return ready ? nil : event
  }

  /* Mouse */

  override func updateTrackingAreas() {
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .inVisibleRect, .activeAlways],
                                   owner: self, userInfo: nil))
  }

  private func button(_ event: NSEvent, _ state: ghostty_input_mouse_state_e, _ button: ghostty_input_mouse_button_e) -> Bool {
    surface.map { ghostty_surface_mouse_button($0, state, button, Keys.mods(event.modifierFlags)) } ?? false
  }

  private func position(_ event: NSEvent, outside: Bool = false) {
    guard let surface else { return }
    let point = convert(event.locationInWindow, from: nil)
    ghostty_surface_mouse_pos(surface, outside ? -1 : point.x, outside ? -1 : frame.height - point.y, Keys.mods(event.modifierFlags))
  }

  private static func other(_ number: Int) -> ghostty_input_mouse_button_e {
    switch number {
    case 2: GHOSTTY_MOUSE_MIDDLE
    case 3: GHOSTTY_MOUSE_EIGHT
    case 4: GHOSTTY_MOUSE_NINE
    default: GHOSTTY_MOUSE_UNKNOWN
    }
  }

  override func mouseDown(with event: NSEvent) {
    pressed = event.locationInWindow
    _ = button(event, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_LEFT)
  }

  override func mouseUp(with event: NSEvent) {
    if skipMouseUp { return skipMouseUp = false }
    hasOpened = false
    _ = button(event, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_LEFT)
    let moved = hypot(event.locationInWindow.x - pressed.x, event.locationInWindow.y - pressed.y) > 3
    if event.modifierFlags.contains(.command), !hasOpened, !moved, let word = wordUnderMouse() { onWord?(word) }
    if let surface { ghostty_surface_mouse_pressure(surface, 0, 0) }
  }
  override func rightMouseDown(with event: NSEvent) {
    if !button(event, GHOSTTY_MOUSE_PRESS, GHOSTTY_MOUSE_RIGHT) { super.rightMouseDown(with: event) }
  }
  override func rightMouseUp(with event: NSEvent) {
    if !button(event, GHOSTTY_MOUSE_RELEASE, GHOSTTY_MOUSE_RIGHT) { super.rightMouseUp(with: event) }
  }
  override func otherMouseDown(with event: NSEvent) { _ = button(event, GHOSTTY_MOUSE_PRESS, Self.other(event.buttonNumber)) }
  override func otherMouseUp(with event: NSEvent) { _ = button(event, GHOSTTY_MOUSE_RELEASE, Self.other(event.buttonNumber)) }
  override func mouseEntered(with event: NSEvent) { position(event) }
  override func mouseExited(with event: NSEvent) { if NSEvent.pressedMouseButtons == 0 { position(event, outside: true) } }
  override func mouseMoved(with event: NSEvent) { position(event) }
  override func mouseDragged(with event: NSEvent) { position(event) }
  override func rightMouseDragged(with event: NSEvent) { position(event) }
  override func otherMouseDragged(with event: NSEvent) { position(event) }

  override func scrollWheel(with event: NSEvent) {
    guard let surface else { return }
    let exact = event.hasPreciseScrollingDeltas
    let phase: Int32 = switch event.momentumPhase {
    case .began: 1
    case .stationary: 2
    case .changed: 3
    case .ended: 4
    case .cancelled: 5
    case .mayBegin: 6
    default: 0
    }
    let factor = exact ? 2.0 : 1.0
    ghostty_surface_mouse_scroll(surface, event.scrollingDeltaX * factor, event.scrollingDeltaY * factor, (exact ? 1 : 0) | phase << 1)
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = NSMenu()
    menu.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "").isEnabled = hasSelection
    menu.addItem(withTitle: "Paste", action: #selector(paste(_:)), keyEquivalent: "")
    menu.autoenablesItems = false
    return menu
  }

  func setCursor(_ shape: ghostty_action_mouse_shape_e) {
    cursor = switch shape {
    case GHOSTTY_MOUSE_SHAPE_TEXT: .iBeam
    case GHOSTTY_MOUSE_SHAPE_POINTER: .pointingHand
    case GHOSTTY_MOUSE_SHAPE_GRAB: .openHand
    case GHOSTTY_MOUSE_SHAPE_GRABBING: .closedHand
    case GHOSTTY_MOUSE_SHAPE_CROSSHAIR: .crosshair
    case GHOSTTY_MOUSE_SHAPE_NOT_ALLOWED: .operationNotAllowed
    case GHOSTTY_MOUSE_SHAPE_NS_RESIZE, GHOSTTY_MOUSE_SHAPE_N_RESIZE, GHOSTTY_MOUSE_SHAPE_S_RESIZE: .rowResize
    case GHOSTTY_MOUSE_SHAPE_EW_RESIZE, GHOSTTY_MOUSE_SHAPE_E_RESIZE, GHOSTTY_MOUSE_SHAPE_W_RESIZE: .columnResize
    default: .arrow
    }
    if let window, NSMouseInRect(convert(window.mouseLocationOutsideOfEventStream, from: nil), bounds, isFlipped) { cursor.set() }
  }

  override func cursorUpdate(with event: NSEvent) { cursor.set() }

  /* Copy and paste */

  var hasSelection: Bool { surface.map(ghostty_surface_has_selection) ?? false }
  @objc func copy(_ sender: Any?) { perform("copy_to_clipboard") }
  @objc func paste(_ sender: Any?) { perform("paste_from_clipboard") }
  override func selectAll(_ sender: Any?) { perform("select_all") }

  override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
  override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    guard let surface, let text = Clipboard.text(on: sender.draggingPasteboard) else { return false }
    ghostty_surface_paste_text(surface, text, UInt(text.utf8.count))
    return true
  }

  /* Keys */

  private var layout: String {
    guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
          let id = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "" }
    return Unmanaged<CFString>.fromOpaque(id).takeUnretainedValue() as String
  }

  func isBinding(_ event: NSEvent) -> Bool {
    guard let surface else { return false }
    var key = Keys.input(event, GHOSTTY_ACTION_PRESS), flags = ghostty_binding_flags_e(0)
    return (event.characters ?? "").withCString {
      key.text = $0
      return ghostty_surface_key_is_binding(surface, key, &flags)
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard event.type == .keyDown, window?.firstResponder === self else { return false }
    if isBinding(event) {
      keyDown(with: event)
      return true
    }
    if onOwnKey?(event) == true { return true }
    let text: String
    switch event.charactersIgnoringModifiers {
    case "\r" where event.modifierFlags.contains(.control): text = "\r"
    case "\r": return false
    case "/" where event.modifierFlags.contains(.control) && event.modifierFlags.isDisjoint(with: [.shift, .command, .option]): text = "_"
    case "/": return false
    default:
      guard event.timestamp != 0 else { return false }
      guard !event.modifierFlags.isDisjoint(with: [.command, .control]) else {
        lastEquivalent = nil
        return false
      }
      guard lastEquivalent == event.timestamp else {
        lastEquivalent = event.timestamp
        return false
      }
      lastEquivalent = nil
      text = event.characters ?? ""
    }
    guard let same = event.with(characters: text, plain: text, flags: event.modifierFlags) else { return false }
    keyDown(with: same)
    return true
  }

  override func keyDown(with event: NSEvent) {
    guard let surface else { return }
    let wanted = Keys.flags(ghostty_surface_key_translation_mods(surface, Keys.mods(event.modifierFlags)))
    var flags = event.modifierFlags
    for flag in [NSEvent.ModifierFlags.shift, .control, .option, .command] {
      if wanted.contains(flag) { flags.insert(flag) } else { flags.remove(flag) }
    }
    let translated = flags == event.modifierFlags ? event : event.with(
      characters: event.characters(byApplyingModifiers: flags) ?? "",
      plain: event.charactersIgnoringModifiers ?? "", flags: flags) ?? event
    let action = event.isARepeat ? GHOSTTY_ACTION_REPEAT : GHOSTTY_ACTION_PRESS
    let hadMarked = marked.length > 0
    let before = hadMarked ? nil : layout
    typed = []
    defer { typed = nil }
    lastEquivalent = nil
    interpretKeyEvents([translated])
    if !hadMarked && before != layout { return }
    syncMarked(clear: hadMarked)
    let composing = marked.length > 0 || hadMarked
    let texts = typed ?? []
    let hidden = { (text: String?) in composing && Keys.isControl(text) }
    if texts.isEmpty {
      if !hidden(event.characters) { send(action, event, translated, Keys.text(translated), composing) }
    } else if hadMarked {
      texts.filter { !hidden($0) }.forEach { commit(action, $0) }
      if Keys.movesAfterCommit(translated) { send(action, event, translated, nil, false) }
    } else {
      texts.filter { !hidden($0) }.forEach { send(action, event, translated, $0, false) }
    }
  }

  override func keyUp(with event: NSEvent) { send(GHOSTTY_ACTION_RELEASE, event, nil, nil, false) }

  override func flagsChanged(with event: NSEvent) {
    guard !hasMarkedText(), let down = Keys.isDown(event) else { return }
    send(down ? GHOSTTY_ACTION_PRESS : GHOSTTY_ACTION_RELEASE, event, nil, nil, false)
  }

  private func send(_ action: ghostty_input_action_e, _ event: NSEvent, _ translated: NSEvent?, _ text: String?, _ composing: Bool) {
    guard let surface else { return }
    var key = Keys.input(event, action, translated?.modifierFlags)
    key.composing = composing
    guard let text, let first = text.utf8.first, first >= 0x20 else { return _ = ghostty_surface_key(surface, key) }
    text.withCString {
      key.text = $0
      _ = ghostty_surface_key(surface, key)
    }
  }

  private func commit(_ action: ghostty_input_action_e, _ text: String) {
    guard let surface else { return }
    var key = ghostty_input_key_s()
    key.action = action
    text.withCString {
      key.text = $0
      _ = ghostty_surface_key(surface, key)
    }
  }

  private func syncMarked(clear: Bool = true) {
    guard let surface else { return }
    if marked.length > 0 {
      ghostty_surface_preedit(surface, marked.string, UInt(marked.string.utf8.count))
    } else if clear {
      ghostty_surface_preedit(surface, nil, 0)
    }
  }
}

/* Input methods */

extension TerminalView: NSTextInputClient {
  func hasMarkedText() -> Bool { marked.length > 0 }
  func markedRange() -> NSRange { marked.length > 0 ? NSRange(location: 0, length: marked.length) : NSRange() }
  func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
  func characterIndex(for point: NSPoint) -> Int { 0 }

  func selectedRange() -> NSRange {
    var text = ghostty_text_s()
    guard let surface, ghostty_surface_read_selection(surface, &text) else { return NSRange() }
    defer { ghostty_surface_free_text(surface, &text) }
    return NSRange(location: Int(text.offset_start), length: Int(text.offset_len))
  }

  func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
    var text = ghostty_text_s()
    guard let surface, range.length > 0, ghostty_surface_read_selection(surface, &text) else { return nil }
    defer { ghostty_surface_free_text(surface, &text) }
    return NSAttributedString(string: String(cString: text.text))
  }

  func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
    marked = NSMutableAttributedString(string: (string as? NSAttributedString)?.string ?? string as? String ?? "")
    if typed == nil { syncMarked() }
  }

  func unmarkText() {
    guard marked.length > 0 else { return }
    marked.mutableString.setString("")
    syncMarked()
  }

  func insertText(_ string: Any, replacementRange: NSRange) {
    let units = Array(((string as? NSAttributedString)?.string as NSString? ?? string as? NSString ?? "").utf16Units)
    var text = String(decoding: units, as: UTF16.self)
    if units.count == 1, UTF16.isLeadSurrogate(units[0]) {
      lead = units[0]
      text = ""
    } else if units.count == 1, UTF16.isTrailSurrogate(units[0]) {
      text = lead.map { String(decoding: [$0, units[0]], as: UTF16.self) } ?? ""
      lead = nil
    }
    unmarkText()
    if typed != nil { return typed!.append(text) }
    if !text.isEmpty { commit(GHOSTTY_ACTION_PRESS, text) }
  }

  func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
    guard let surface, let window else { return .zero }
    var x = 0.0, y = 0.0, width = 0.0, height = 0.0
    ghostty_surface_ime_point(surface, &x, &y, &width, &height)
    let rect = NSRect(x: x, y: frame.height - y, width: range.length == 0 ? 0 : width, height: max(height, cellSize.height))
    return window.convertToScreen(convert(rect, to: nil))
  }

  override func doCommand(by selector: Selector) {
    if let lastEquivalent, let event = NSApp.currentEvent, event.timestamp == lastEquivalent { NSApp.sendEvent(event) }
  }
}

private extension NSString {
  var utf16Units: [UInt16] { (0..<length).map(character(at:)) }
}

extension NSAppearance {
  var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
