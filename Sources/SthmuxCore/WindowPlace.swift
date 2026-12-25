import CoreGraphics

public enum WindowPlace {
  public static let least = CGSize(width: 480, height: 300)

  public static func usable(_ frame: CGRect, on screens: [CGRect]) -> CGRect? {
    let numbers = [frame.origin.x, frame.origin.y, frame.size.width, frame.size.height]
    guard numbers.allSatisfy({ abs($0) < 100_000 }), frame.size.width > 0, frame.size.height > 0,
          let screen = screens.max(by: { area(frame, $0) < area(frame, $1) }), area(frame, screen) > 0 else { return nil }
    var place = frame
    place.size.width = min(max(frame.width, least.width), max(screen.width, least.width))
    place.size.height = min(max(frame.height, least.height), max(screen.height, least.height))
    let top = CGRect(x: place.minX, y: place.maxY - 28, width: place.width, height: 28).intersection(screen)
    if place.size != frame.size || top.width < 100 || top.height < 20 {
      place.origin.x = max(screen.minX, min(place.minX, screen.maxX - place.width))
      place.origin.y = max(screen.minY, min(place.minY, screen.maxY - place.height))
    }
    return place
  }

  private static func area(_ a: CGRect, _ b: CGRect) -> CGFloat {
    let both = a.intersection(b)
    return both.isNull ? 0 : both.width * both.height
  }
}
