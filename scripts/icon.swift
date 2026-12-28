import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func color(_ rgb: UInt32) -> NSColor {
  NSColor(
    srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
    blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
func draw(_ size: Int, _ url: URL) throws {
  let bmp = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bmp)
  let ctx = NSGraphicsContext.current!.cgContext
  let scale = CGFloat(size) / 1024
  ctx.scaleBy(x: scale, y: scale)
  let shape = NSBezierPath(
    roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190)
  ctx.saveGState()
  ctx.setShadow(
    offset: CGSize(width: 0, height: -18), blur: 25,
    color: NSColor.black.withAlphaComponent(0.23).cgColor)
  color(0x044554).setFill()
  shape.fill()
  ctx.restoreGState()
  NSGradient(colors: [color(0x032f48), color(0x00636e), color(0x11b4a7)])!.draw(
    in: shape, angle: 75)
  NSColor.white.withAlphaComponent(0.24).setStroke()
  shape.lineWidth = 3
  shape.stroke()
  func face(_ p: [CGPoint], _ top: UInt32, _ bottom: UInt32) {
    let f = NSBezierPath()
    f.move(to: p[0])
    p.dropFirst().forEach { f.line(to: $0) }
    f.close()
    NSGradient(starting: color(bottom), ending: color(top))!.draw(in: f, angle: 90)
  }
  func pt(_ x: Int, _ y: Int) -> CGPoint { CGPoint(x: x, y: y) }
  face([pt(253, 514), pt(513, 662), pt(771, 514), pt(512, 367)], 0x69fff0, 0x12cabb)
  face([pt(302, 492), pt(490, 601), pt(490, 461), pt(302, 351)], 0xc3fff6, 0x4aeada)
  face([pt(490, 601), pt(682, 492), pt(682, 351), pt(490, 461)], 0x1fc0bf, 0x00737d)
  face([pt(302, 492), pt(490, 601), pt(682, 492), pt(490, 382)], 0xe6fffa, 0x92fff0)
  face([pt(490, 601), pt(682, 492), pt(682, 636), pt(490, 746)], 0xffffff, 0xc5fff4)
  face([pt(302, 492), pt(490, 601), pt(490, 746), pt(302, 636)], 0x86f3e5, 0x29c9c2)
  face([pt(302, 636), pt(490, 746), pt(682, 636), pt(490, 527)], 0xffffff, 0xe4fffd)
  face([pt(490, 527), pt(682, 636), pt(682, 492), pt(490, 382)], 0x7ee6dc, 0x3dbfb6)
  face([pt(302, 636), pt(490, 527), pt(490, 382), pt(302, 492)], 0xf7fffd, 0xc1f8f0)
  face(
    [pt(201, 508), pt(490, 409), pt(821, 543), pt(685, 330), pt(490, 259), pt(316, 333)], 0x042f47,
    0x052a46)
  face([pt(217, 474), pt(490, 378), pt(490, 252), pt(325, 312)], 0xffffff, 0xb1f3ea)
  face([pt(490, 378), pt(804, 508), pt(676, 312), pt(490, 252)], 0x68ffe9, 0x11c1b1)
  NSGraphicsContext.restoreGraphicsState()
  try bmp.representation(using: .png, properties: [:])!.write(to: url)
}
for n in [16, 32, 128, 256, 512] {
  for s in 1...2 {
    try draw(n * s, dir.appendingPathComponent("icon_\(n)x\(n)" + (s == 2 ? "@2x" : "") + ".png"))
  }
}
