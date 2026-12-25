import CoreGraphics
import Testing
import SthmuxCore

@Test(arguments: [(300, 300), (300.4, 300), (161, 161), (159, 160), (110, 160), (109, nil), (-50, nil), (479, 479), (481, 480), (2_000, 480)] as [(CGFloat, CGFloat?)])
func theSidePanelStopsAtItsLimitsAndThenCloses(x: CGFloat, width: CGFloat?) {
  #expect(SidePanel.width(at: x, room: 1_200) == width)
}

@Test func theSidePanelLeavesHalfTheWindow() {
  #expect(SidePanel.width(at: 470, room: 700) == 350)
  #expect(SidePanel.fit(400, room: 700) == 350)
  #expect(SidePanel.fit(400, room: 100) == SidePanel.least)
  #expect(SidePanel.fit(20, room: 1_200) == SidePanel.least)
}
