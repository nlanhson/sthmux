import AppKit

let set = URL(filePath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let pixels = size * scale, unit = CGFloat(pixels) / 1024
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let plate = NSBezierPath(roundedRect: NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit), xRadius: 185 * unit, yRadius: 185 * unit)
    NSGradient(starting: NSColor(srgbRed: 0.24, green: 0.22, blue: 0.21, alpha: 1), ending: NSColor(srgbRed: 0.13, green: 0.13, blue: 0.13, alpha: 1))!.draw(in: plate, angle: -90)
    NSColor(srgbRed: 0.92, green: 0.86, blue: 0.70, alpha: 1).set()
    let center = NSPoint(x: 512 * unit, y: 512 * unit), radius = 190 * unit
    let ring = NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    ring.lineWidth = 52 * unit
    ring.stroke()
    let half = NSBezierPath()
    half.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 270)
    half.close()
    half.fill()
    try image.representation(using: .png, properties: [:])!.write(to: set.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
  }
}
