import AppKit

let dir = "Focus.iconset"
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = base * scale
    let c = CGContext(
      data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(n) / 100, y: CGFloat(n) / 100)
    c.addPath(
      CGPath(
        roundedRect: CGRect(x: 5, y: 5, width: 90, height: 90), cornerWidth: 21, cornerHeight: 21,
        transform: nil))
    c.clip()
    let a = CGColor(red: 0.05, green: 0.47, blue: 0.40, alpha: 1)
    let b = CGColor(red: 0.015, green: 0.18, blue: 0.22, alpha: 1)
    c.drawLinearGradient(
      CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [a, b] as CFArray, locations: nil)!,
      start: CGPoint(x: 0, y: 95), end: CGPoint(x: 90, y: 0),
      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    c.setStrokeColor(CGColor(red: 0.7, green: 1, blue: 0.84, alpha: 1))
    c.setLineWidth(5)
    c.setLineJoin(.round)
    c.setLineCap(.round)
    c.move(to: CGPoint(x: 50, y: 80))
    c.addLine(to: CGPoint(x: 75, y: 69))
    c.addCurve(
      to: CGPoint(x: 50, y: 20), control1: CGPoint(x: 76, y: 42), control2: CGPoint(x: 70, y: 32))
    c.addCurve(
      to: CGPoint(x: 25, y: 69), control1: CGPoint(x: 30, y: 32), control2: CGPoint(x: 24, y: 42))
    c.closePath()
    c.strokePath()
    c.move(to: CGPoint(x: 38, y: 52))
    c.addLine(to: CGPoint(x: 47, y: 43))
    c.addLine(to: CGPoint(x: 63, y: 60))
    c.strokePath()
    let suffix = scale == 1 ? "" : "@2x"
    try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
      .write(to: URL(fileURLWithPath: "\(dir)/icon_\(base)x\(base)\(suffix).png"))
  }
}
