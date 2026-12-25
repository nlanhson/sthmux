import AppKit

struct Theme {
  static let blue = NSColor(srgbRed: 0, green: 145.0 / 255, blue: 1, alpha: 1)

  let back, front, bar, row, line, soft, fill: NSColor
  let found, foundText, now, nowText: NSColor
  let opacity, dimming: Double

  init(_ config: Config) {
    let back = config.color("background") ?? .black, front = config.color("foreground") ?? .white
    opacity = min(max(config.number("background-opacity") ?? 1, 0), 1)
    dimming = 1 - min(max(config.number("unfocused-split-opacity") ?? 0.7, 0.15), 1)
    fill = config.color("unfocused-split-fill") ?? back
    let mix = { (part: Double) in back.blended(withFraction: part, of: front) ?? back }
    self.back = back.withAlphaComponent(opacity)
    self.front = front
    bar = mix(0.05).withAlphaComponent(opacity)
    row = front.withAlphaComponent(0.09)
    line = front.withAlphaComponent(0.10)
    soft = mix(0.66)
    found = config.color("search-background") ?? .systemYellow
    foundText = config.color("search-foreground") ?? .black
    now = config.color("search-selected-background") ?? .systemOrange
    nowText = config.color("search-selected-foreground") ?? .black
  }

  var window: NSColor { opacity < 1 ? .white.withAlphaComponent(0.001) : back }
  var isDark: Bool { (back.usingColorSpace(.sRGB)?.brightnessComponent ?? 0) < 0.5 }
}

enum Motion {
  static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
  private static let key = "sthmux.slide"

  static func slide(_ view: NSView, from old: CGRect, to new: CGRect? = nil, under parent: (from: CGPoint, to: CGPoint) = (.zero, .zero)) {
    let new = new ?? view.frame
    guard let layer = view.layer, !isReduced, old != new || parent.from != parent.to else { return }
    let scale = view.window?.backingScaleFactor ?? 1
    let places = (0...steps).map { step in
      let left = pow(1 - Double(step) / Double(steps), 2)
      let mix = { (from: CGFloat, to: CGFloat) in ((to + (from - to) * left) * scale + 0.500001).rounded(.down) / scale }
      let (x, y) = (mix(parent.from.x, parent.to.x), mix(parent.from.y, parent.to.y))
      let (minX, minY) = (mix(parent.from.x + old.minX, parent.to.x + new.minX), mix(parent.from.y + old.minY, parent.to.y + new.minY))
      let (maxX, maxY) = (mix(parent.from.x + old.maxX, parent.to.x + new.maxX), mix(parent.from.y + old.maxY, parent.to.y + new.maxY))
      return place(CGRect(x: minX - x, y: minY - y, width: maxX - minX, height: maxY - minY), of: view)
    }
    let group = CAAnimationGroup()
    group.animations = [change("position", places.map { NSValue(point: $0.position) }), change("bounds.size", places.map { NSValue(size: $0.size) })]
    group.isRemovedOnCompletion = new == view.frame
    group.fillMode = .forwards
    add(group, to: layer)
  }

  static func stop(_ view: NSView) { view.layer?.removeAnimation(forKey: key) }

  static func fade(_ view: NSView) {
    guard let layer = view.layer, !isReduced else { return }
    let group = CAAnimationGroup()
    group.animations = [change("opacity", (0...steps).map { Double($0) / Double(steps) })]
    add(group, to: layer)
  }

  static func then(_ done: @escaping () -> Void) {
    if isReduced { done() } else { DispatchQueue.main.asyncAfter(deadline: .now() + time, execute: done) }
  }

  static func start(of view: NSView) -> CGRect? { group(view).flatMap { $0.isLive ? read(view, $0.group, \.first) : nil } }
  static func end(of view: NSView) -> CGRect? { group(view).flatMap { $0.isLive ? read(view, $0.group, \.last) : nil } }

  static func current(_ view: NSView) -> CGRect {
    guard let (group, isLive) = group(view) else { return view.frame }
    if isLive, let now = view.layer?.presentation() { return frame(view, now.position, now.bounds.size) }
    return group.isRemovedOnCompletion ? view.frame : read(view, group, \.last) ?? view.frame
  }

  private static func group(_ view: NSView) -> (group: CAAnimationGroup, isLive: Bool)? {
    guard let group = view.layer?.animation(forKey: key) as? CAAnimationGroup, let end = group.value(forKey: "end") as? Double else { return nil }
    return (group, CACurrentMediaTime() < end)
  }

  private static func read(_ view: NSView, _ group: CAAnimationGroup, _ side: KeyPath<[Any], Any?>) -> CGRect? {
    guard let moves = group.animations as? [CAKeyframeAnimation],
          let position = moves.first(where: { $0.keyPath == "position" })?.values?[keyPath: side] as? NSValue,
          let size = moves.first(where: { $0.keyPath == "bounds.size" })?.values?[keyPath: side] as? NSValue else { return nil }
    return frame(view, position.pointValue, size.sizeValue)
  }

  private static let steps = 48
  private static let time = 0.16

  private static func add(_ group: CAAnimationGroup, to layer: CALayer) {
    group.duration = time
    group.setValue(CACurrentMediaTime() + time, forKey: "end")
    layer.add(group, forKey: key)
  }

  private static func change(_ path: String, _ values: [Any]) -> CAKeyframeAnimation {
    let change = CAKeyframeAnimation(keyPath: path)
    change.values = values
    change.calculationMode = .discrete
    change.keyTimes = (0...values.count).map { NSNumber(value: Double($0) / Double(values.count)) }
    change.duration = time
    return change
  }

  private static func isUpsideDown(_ view: NSView) -> Bool {
    guard let layer = view.layer, let parent = view.superview, parent.isFlipped else { return false }
    return layer.superlayer?.isGeometryFlipped != true
  }

  private static func place(_ frame: CGRect, of view: NSView) -> (position: CGPoint, size: CGSize) {
    let anchor = view.layer!.anchorPoint
    let y = isUpsideDown(view) ? view.superview!.bounds.height - frame.maxY : frame.minY
    return (CGPoint(x: frame.minX + frame.width * anchor.x, y: y + frame.height * anchor.y), frame.size)
  }

  private static func frame(_ view: NSView, _ position: CGPoint, _ size: CGSize) -> CGRect {
    let anchor = view.layer!.anchorPoint
    let origin = CGPoint(x: position.x - size.width * anchor.x, y: position.y - size.height * anchor.y)
    return CGRect(x: origin.x, y: isUpsideDown(view) ? view.superview!.bounds.height - origin.y - size.height : origin.y, width: size.width, height: size.height)
  }
}
