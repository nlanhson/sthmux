import CoreGraphics

public enum SidePanel {
  public static let usual: CGFloat = 240, least: CGFloat = 160, most: CGFloat = 480, shut: CGFloat = 110

  public static func width(at x: CGFloat, room: CGFloat) -> CGFloat? { x < shut ? nil : fit(x, room: room) }
  public static func fit(_ width: CGFloat, room: CGFloat) -> CGFloat { max(least, min(width, most, room / 2)).rounded() }
}
