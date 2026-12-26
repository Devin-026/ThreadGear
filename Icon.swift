// Build-time vector drawing for the menu bar utility.
import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let pixels = size * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let f = CGFloat(pixels) / 1024
    ctx.cgContext.scaleBy(x: f, y: f)
    let background = NSBezierPath(
      roundedRect: NSRect(x: 88, y: 88, width: 848, height: 848), xRadius: 195, yRadius: 195)
    NSGradient(
      starting: NSColor(srgbRed: 0.02, green: 0.23, blue: 0.29, alpha: 1),
      ending: NSColor(srgbRed: 0.02, green: 0.65, blue: 0.58, alpha: 1))!.draw(
        in: background, angle: 68)
    for (i, x) in [397.0, 646.0, 475.0].enumerated() {
      let y = CGFloat(700 - i * 188)
      NSColor.white.setFill()
      NSBezierPath(
        roundedRect: NSRect(x: 244, y: y - 23, width: 536, height: 46), xRadius: 23, yRadius: 23
      ).fill()
      NSBezierPath(ovalIn: NSRect(x: x - 68, y: y - 68, width: 136, height: 136)).fill()
      NSColor(srgbRed: 0, green: 0.35, blue: 0.36, alpha: 1).setFill()
      NSBezierPath(ovalIn: NSRect(x: x - 31, y: y - 31, width: 62, height: 62)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent(name))
  }
}
