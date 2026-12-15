import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func bitmap(_ size: Int) -> Data {
  let space = CGColorSpace(name: CGColorSpace.sRGB)!
  let c = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: space,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
  let bg = CGPath(
    roundedRect: CGRect(x: 90, y: 90, width: 844, height: 844), cornerWidth: 194, cornerHeight: 194,
    transform: nil)
  c.saveGState()
  c.setShadow(offset: CGSize(width: 0, height: -12), blur: 18, color: CGColor(gray: 0, alpha: 0.3))
  c.addPath(bg)
  c.setFillColor(CGColor(gray: 0.12, alpha: 1))
  c.fillPath()
  c.restoreGState()
  c.addPath(bg)
  c.clip()
  let coat = CGGradient(
    colorsSpace: space,
    colors: [
      CGColor(red: 0.15, green: 0.23, blue: 0.31, alpha: 1),
      CGColor(red: 0.04, green: 0.055, blue: 0.08, alpha: 1),
    ] as CFArray, locations: nil)!
  c.drawLinearGradient(
    coat, start: CGPoint(x: 200, y: 920), end: CGPoint(x: 720, y: 100),
    options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
  c.addPath(bg)
  c.setStrokeColor(CGColor(gray: 1, alpha: 0.22))
  c.setLineWidth(9)
  c.strokePath()
  c.translateBy(x: 512, y: 512)
  c.rotate(by: -0.6)
  let ball = CGRect(x: -289, y: -289, width: 578, height: 578)
  c.setShadow(offset: CGSize(width: 0, height: -6), blur: 22, color: CGColor(gray: 0, alpha: 0.25))
  c.setFillColor(CGColor(red: 0.82, green: 0.98, blue: 0.32, alpha: 1))
  c.fillEllipse(in: ball)
  c.addEllipse(in: ball)
  c.clip()
  let grad = CGGradient(
    colorsSpace: space,
    colors: [
      CGColor(red: 0.92, green: 1, blue: 0.52, alpha: 1),
      CGColor(red: 0.77, green: 0.97, blue: 0.20, alpha: 1),
    ] as CFArray, locations: nil)!
  c.drawLinearGradient(
    grad, start: CGPoint(x: -220, y: 195), end: CGPoint(x: 190, y: -200),
    options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
  c.setShadow(offset: .zero, blur: 0, color: nil)
  c.setStrokeColor(CGColor(red: 0.073, green: 0.11, blue: 0.14, alpha: 1))
  c.setLineWidth(40)
  for x in [-390, 390] { c.strokeEllipse(in: CGRect(x: x - 296, y: -308, width: 592, height: 616)) }
  let data = NSMutableData()
  let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
  CGImageDestinationAddImage(dest, c.makeImage()!, nil)
  precondition(CGImageDestinationFinalize(dest))
  return data as Data
}
func pack(_ key: String, _ payload: Data) -> Data {
  var size = UInt32(payload.count + 8).bigEndian
  return Data(key.utf8) + Data(bytes: &size, count: 4) + payload
}
var bytes = Data()
for (key, n) in [
  ("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256), ("ic09", 512),
  ("ic10", 1024), ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512),
] {
  bytes += pack(key, bitmap(n))
}
try pack("icns", bytes).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
