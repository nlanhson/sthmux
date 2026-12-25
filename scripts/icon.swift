import AppKit
import CoreImage

let set = URL(filePath: CommandLine.arguments[1]), space = CGColorSpace(name: CGColorSpace.sRGB)!
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
  CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}

func box(_ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ radius: CGFloat) -> CGPath {
  CGPath(roundedRect: CGRect(x: x, y: y, width: size, height: size), cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func canvas(_ pixels: Int) -> CGContext {
  let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  let unit = CGFloat(pixels) / 1024
  context.translateBy(x: 0, y: CGFloat(pixels))
  context.scaleBy(x: unit, y: -unit)
  return context
}

func fill(_ context: CGContext, _ path: CGPath, _ colors: [CGColor], from start: CGPoint, to end: CGPoint) {
  context.saveGState()
  context.addPath(path)
  context.clip()
  context.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!, start: start, end: end,
                             options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
  context.restoreGState()
}

func shadow(_ context: CGContext, _ path: CGPath, down: CGFloat, blur: CGFloat, _ tint: CGColor, unit: CGFloat) {
  context.saveGState()
  context.setShadow(offset: CGSize(width: 0, height: -down * unit), blur: blur * 2 * unit, color: tint)
  context.addPath(path)
  context.setFillColor(color(0xFFFFFF))
  context.fillPath()
  context.restoreGState()
}

let prompt: CGPath = {
  let path = CGMutablePath()
  path.move(to: CGPoint(x: 424, y: 470))
  path.addQuadCurve(to: CGPoint(x: 444, y: 450), control: CGPoint(x: 424, y: 450))
  path.addLine(to: CGPoint(x: 484, y: 450))
  path.addQuadCurve(to: CGPoint(x: 511, y: 462), control: CGPoint(x: 500, y: 450))
  path.addLine(to: CGPoint(x: 590, y: 549))
  path.addQuadCurve(to: CGPoint(x: 590, y: 575), control: CGPoint(x: 602, y: 562))
  path.addLine(to: CGPoint(x: 511, y: 662))
  path.addQuadCurve(to: CGPoint(x: 484, y: 674), control: CGPoint(x: 500, y: 674))
  path.addLine(to: CGPoint(x: 444, y: 674))
  path.addQuadCurve(to: CGPoint(x: 424, y: 654), control: CGPoint(x: 424, y: 674))
  path.addQuadCurve(to: CGPoint(x: 431, y: 637), control: CGPoint(x: 424, y: 645))
  path.addLine(to: CGPoint(x: 489, y: 573))
  path.addQuadCurve(to: CGPoint(x: 489, y: 551), control: CGPoint(x: 499, y: 562))
  path.addLine(to: CGPoint(x: 431, y: 487))
  path.addQuadCurve(to: CGPoint(x: 424, y: 470), control: CGPoint(x: 424, y: 479))
  path.closeSubpath()
  path.addRoundedRect(in: CGRect(x: 614, y: 612, width: 110, height: 62), cornerWidth: 17, cornerHeight: 17)
  return path
}()

func icon(_ pixels: Int) -> CGImage {
  let context = canvas(pixels), unit = CGFloat(pixels) / 1024
  let plate = box(100, 100, 824, 185), back = box(226, 222, 376, 98), front = box(342, 338, 460, 116)
  let mist = [color(0xDBE2E9), color(0xB4C1CE)], ends = (CGPoint(x: 300, y: 222), CGPoint(x: 530, y: 598))

  shadow(context, plate, down: 12, blur: 16, color(0x232C37, 0.22), unit: unit)
  fill(context, plate, [color(0xFFFFFF), color(0xE6EAEF)], from: CGPoint(x: 0, y: 100), to: CGPoint(x: 0, y: 924))

  shadow(context, back, down: 16, blur: 22, color(0x4D5D6F, 0.26), unit: unit)
  fill(context, back, mist, from: ends.0, to: ends.1)
  shadow(context, front, down: 16, blur: 22, color(0x4D5D6F, 0.26), unit: unit)
  fill(context, front, [color(0x7C90A4), color(0x586C82)], from: CGPoint(x: 400, y: 338), to: CGPoint(x: 744, y: 798))

  let behind = canvas(pixels), whole = CGRect(x: 0, y: 0, width: pixels, height: pixels)
  fill(behind, back, mist, from: ends.0, to: ends.1)
  let soft = CIImage(cgImage: behind.makeImage()!).applyingGaussianBlur(sigma: 26 * unit).cropped(to: whole)
  context.saveGState()
  context.addPath(front)
  context.clip()
  context.concatenate(context.ctm.inverted())
  context.setAlpha(0.34)
  context.draw(CIContext(options: [.workingColorSpace: space]).createCGImage(soft, from: whole, format: .RGBA8, colorSpace: space)!, in: whole)
  context.restoreGState()

  let edge = box(344, 340, 456, 114).copy(strokingWithWidth: 4, lineCap: .round, lineJoin: .round, miterLimit: 1)
  fill(context, edge, [color(0xFFFFFF, 0.5), color(0xFFFFFF, 0.12)], from: CGPoint(x: 0, y: 340), to: CGPoint(x: 0, y: 796))
  fill(context, prompt, [color(0xFFFFFF), color(0xD9E1E9)], from: CGPoint(x: 424, y: 450), to: CGPoint(x: 724, y: 674))
  return context.makeImage()!
}

for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let image = NSBitmapImageRep(cgImage: icon(size * scale))
    try image.representation(using: .png, properties: [:])!.write(to: set.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
  }
}
