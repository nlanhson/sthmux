import AppKit
import Testing
@testable import SthmuxApp

@MainActor private func bar(_ names: [String], dots: [Dot] = [], width: CGFloat) -> PaneBar {
  let bar = PaneBar(frame: NSRect(x: 0, y: 0, width: width, height: 28))
  bar.tabs = names.enumerated().map { .init(item: UUID(), title: $1, dot: dots.isEmpty ? .idle : dots[$0], selected: $0 == 0) }
  bar.layoutSubtreeIfNeeded()
  return bar
}

@MainActor @Test func tabsFitTheirNames() {
  let frames = bar(["a", "Add dark mode"], width: 800).tabFrames
  #expect(frames[0] == CGRect(x: 0, y: 0, width: 48, height: 28))
  #expect(frames[1].minX == 48)
  #expect(frames[1].width > 90 && frames[1].width < 130)
}

@MainActor @Test func aLongNameStopsAtTheLimit() {
  let long = bar([String(repeating: "long name ", count: 20)], width: 800)
  #expect(long.tabFrames[0].width == 220)
  #expect(long.isCut(at: 0))
  #expect(!bar(["short"], width: 800).isCut(at: 0))
}

@MainActor @Test func tabsShrinkToFitButNotBelowTheLimit() {
  let names = Array(repeating: "A rather long tab name here", count: 4)
  let frames = bar(names, width: 400).tabFrames
  #expect(frames.map(\.width) == [100, 100, 100, 100])
  #expect(bar(names, width: 100).tabFrames.allSatisfy { $0.width == 48 })
}

@MainActor @Test func shortTabsKeepTheirSizeWhenOthersShrink() {
  let frames = bar(["a", String(repeating: "x", count: 60), String(repeating: "y", count: 60)], width: 300).tabFrames
  #expect(frames.map(\.width) == [48, 126, 126])
}

@MainActor @Test func noClaudeMeansNoDotAndNoGap() {
  let names = ["Add dark mode"]
  let with = bar(names, dots: [.idle], width: 800).tabFrames[0].width
  let without = bar(names, dots: [Dot.none], width: 800).tabFrames[0].width
  #expect(with - without == 17)
}

@MainActor @Test func everyDotHasTheSameSize() {
  let sizes = [Dot.idle, .working, .done].map { dot in
    let view = DotView(frame: NSRect(x: 0, y: 0, width: 11, height: 11))
    view.dot = dot
    return view.inkBounds
  }
  #expect(sizes[0] == sizes[1] && sizes[1] == sizes[2])
}
