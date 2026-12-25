import CoreGraphics
import Testing
import SthmuxCore

private let desk = CGRect(x: 0, y: 70, width: 1920, height: 1100), side = CGRect(x: 1920, y: 0, width: 1280, height: 800)

@Test func aGoodWindowStaysWhereItWas() {
  for frame in [CGRect(x: 100, y: 200, width: 900, height: 700), CGRect(x: -300, y: 100, width: 900, height: 700), CGRect(x: 2000, y: 20, width: 900, height: 700), desk] {
    #expect(WindowPlace.usable(frame, on: [desk, side]) == frame)
  }
}

@Test func aDamagedWindowIsNotUsed() {
  for frame in [CGRect(x: 0, y: 0, width: 1e308, height: 1e308), CGRect(x: -1e308, y: 5, width: 2e307, height: 9), CGRect(x: 0, y: 100, width: 0, height: 0),
                CGRect(origin: CGPoint(x: 0, y: 100), size: CGSize(width: -900, height: -700)), CGRect(x: CGFloat.nan, y: 0, width: 900, height: 700), .null, .infinite] {
    #expect(WindowPlace.usable(frame, on: [desk, side]) == nil)
  }
}

@Test func aWindowFromAnotherScreenComesBackIntoView() {
  #expect(WindowPlace.usable(CGRect(x: 5_000, y: 200, width: 900, height: 700), on: [desk]) == nil)
  #expect(WindowPlace.usable(CGRect(x: 100, y: 200, width: 900, height: 700), on: []) == nil)
  #expect(WindowPlace.usable(CGRect(x: 1_890, y: 200, width: 900, height: 700), on: [desk]) == CGRect(x: 1_020, y: 200, width: 900, height: 700))
  #expect(WindowPlace.usable(CGRect(x: 100, y: 900, width: 900, height: 700), on: [desk]) == CGRect(x: 100, y: 470, width: 900, height: 700))
  #expect(WindowPlace.usable(CGRect(x: 0, y: 0, width: 3_000, height: 2_000), on: [desk]) == desk)
  #expect(WindowPlace.usable(CGRect(x: 100, y: 200, width: 20, height: 20), on: [desk])?.size == WindowPlace.least)
}
