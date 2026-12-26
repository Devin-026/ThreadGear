// Compile the same transparent artwork to the macOS icon set and Windows ICO.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let logo = NSImage(contentsOfFile: "Logo.png")!
func png(_ pixels: Int) throws -> Data {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
    bitsPerPixel: 0)!
  let ctx = NSGraphicsContext(bitmapImageRep: rep)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = ctx
  ctx.imageInterpolation = .high
  logo.draw(
    in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy,
    fraction: 1)
  NSGraphicsContext.restoreGraphicsState()
  return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try png(size * scale).write(to: folder.appendingPathComponent(name))
  }
}
if CommandLine.arguments.count > 2 {
  let dims = [16, 24, 32, 48, 64, 128, 256]
  var header = Data([0, 0, 1, 0, UInt8(dims.count), 0])
  var images = Data()
  for n in dims {
    let bytes = try png(n)
    let side = UInt8(truncatingIfNeeded: n)
    header.append(contentsOf: [side, side, 0, 0, 1, 0, 32, 0])
    for value in [bytes.count, 6 + 16 * dims.count + images.count] {
      withUnsafeBytes(of: UInt32(value).littleEndian) { header.append(contentsOf: $0) }
    }
    images.append(bytes)
  }
  try (header + images).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
