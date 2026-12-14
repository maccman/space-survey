import CoreGraphics
import Foundation
import ImageIO

let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: Int) -> CGColor {
  CGColor(
    red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let g = CGContext(
  data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: rgb,
  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
g.translateBy(x: 0, y: 1024)
g.scaleBy(x: 1, y: -1)
g.drawLinearGradient(
  CGGradient(
    colorsSpace: rgb, colors: [color(0x28455E), color(0x102439)] as CFArray, locations: nil)!,
  start: .zero, end: CGPoint(x: 300, y: 1024), options: .drawsAfterEndLocation)
func face(_ hex: Int, _ a: [Int]) {
  for i in stride(from: 0, to: a.count, by: 2) {
    let p = CGPoint(x: a[i], y: a[i + 1])
    if i == 0 { g.move(to: p) } else { g.addLine(to: p) }
  }
  g.closePath()
  g.setFillColor(color(hex))
  g.fillPath()
}
// Isometric cutaway with a bright survey point
face(0x829BB2, [164, 667, 512, 852, 512, 909, 164, 723])
face(0xCDD9E5, [512, 852, 860, 667, 860, 723, 512, 909])
face(0xF5F7FA, [164, 667, 512, 482, 860, 667, 512, 852])
face(0xACC6D9, [164, 667, 164, 325, 512, 140, 512, 482])
face(0xE6EFF6, [512, 140, 860, 325, 860, 667, 512, 482])
face(0xFFFFFF, [164, 325, 512, 140, 860, 325, 800, 357, 512, 204, 224, 357])
face(0xFBFCFF, [164, 325, 224, 357, 224, 635, 164, 667])
face(0xB0C9DC, [860, 325, 800, 357, 800, 635, 860, 667])
face(0x85A5BC, [224, 357, 512, 204, 512, 482, 224, 635])
face(0x182F46, [301, 396, 435, 325, 435, 523, 301, 594])
face(0xF57740, [512, 545, 740, 666, 512, 786, 284, 666])
face(0xFFAA62, [512, 545, 740, 666, 512, 674])
g.setFillColor(color(0xFF713A))
g.fillEllipse(in: CGRect(x: 586, y: 352, width: 133, height: 133))
let url = URL(fileURLWithPath: "assets/icon.png")
let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(dest, g.makeImage()!, nil)
precondition(CGImageDestinationFinalize(dest))
