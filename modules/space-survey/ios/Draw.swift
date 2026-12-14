import ImageIO
import UIKit
import simd

extension UIColor {
  convenience init(hex: Int, opacity: CGFloat = 1) {
    self.init(
      red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
      blue: CGFloat(hex & 255) / 255, alpha: opacity)
  }
}
enum Ink {
  static let navy = UIColor(hex: 0x192D40), accent = UIColor(hex: 0xF47745),
    pale = UIColor(hex: 0xF5F7FA), blue = UIColor(hex: 0x6A899C)
  static func material(_ part: Part) -> UIColor {
    switch part.kind {
    case "wall": return UIColor(hex: part.confidence == "low" ? 0xFFBC80 : 0xDFE6EB)
    case "window": return UIColor(hex: 0x91BED1)
    case "sofa", "chair": return UIColor(hex: 0xE88256)
    case "storage": return UIColor(hex: 0x829F9E)
    default: return UIColor(hex: 0xC9A27C)
    }
  }
}

struct PlanMap {
  let size: CGSize
  let bounds: Bounds
  var yaw: Float = 0
  init(_ size: CGSize, _ survey: Survey, margin: CGFloat = 0.08) {
    let angle = survey.analysis?.layout?.yaw ?? 0
    let points = survey.fitted.rooms.flatMap { r in
      r.floors.flatMap { $0 } + r.walls.flatMap { [$0.start, $0.end] }
    }
    self.init(size, Bounds(points.map { LayoutFit.rotate($0, -angle) }), margin: margin)
    yaw = angle
  }
  let scale: CGFloat
  init(_ size: CGSize, _ bounds: Bounds, margin: CGFloat = 0.13) {
    self.size = size
    self.bounds = bounds
    scale =
      min(
        size.width / CGFloat(max(0.5, bounds.size.x)),
        size.height / CGFloat(max(0.5, bounds.size.y))) * (1 - 2 * margin)
  }
  func pt(_ value: P) -> CGPoint {
    let p = LayoutFit.rotate(value, -yaw)
    return CGPoint(
      x: size.width / 2 + CGFloat(p.x - bounds.center.x) * scale,
      y: size.height / 2 - CGFloat(p.y - bounds.center.y) * scale)
  }
  func world(_ point: CGPoint) -> P {
    LayoutFit.rotate(
      bounds.center
        + P(
          Float((point.x - size.width / 2) / scale), Float((size.height / 2 - point.y) / scale), 0),
      yaw)
  }
  func nearest(_ point: CGPoint, _ parts: [Part]) -> Part? {
    let target = world(point)
    var best: Part?
    var distance = Float(28 / scale)
    for part in parts where part.kind == "wall" || part.aperture {
      let offset = flat(target - part.center)
      let x = max(-part.width / 2, min(part.width / 2, dot(offset, part.axis)))
      let d = length(offset - part.axis * x) - (part.aperture ? 0.012 : 0)
      if d < distance {
        distance = d
        best = part
      }
    }
    return best
  }
}

enum Draw {
  static func render(_ width: CGFloat, _ height: CGFloat, _ body: (CGContext) -> Void) -> UIImage {
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = false
    return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image
    { body($0.cgContext) }
  }
  static func text(
    _ text: String, _ p: CGPoint, _ size: CGFloat, _ color: UIColor = Ink.navy, bold: Bool = false,
    background: Bool = false
  ) {
    let attrs: [NSAttributedString.Key: Any] = [
      .font: UIFont.systemFont(ofSize: size, weight: bold ? .bold : .medium),
      .foregroundColor: color,
    ]
    let rect = NSAttributedString(string: text, attributes: attrs).size()
    let at = CGPoint(x: p.x - rect.width / 2, y: p.y - rect.height / 2)
    if background {
      UIColor.white.withAlphaComponent(0.93).setFill()
      UIBezierPath(
        roundedRect: CGRect(origin: at, size: rect).insetBy(dx: -5, dy: -3), cornerRadius: 5
      ).fill()
    }
    text.draw(at: at, withAttributes: attrs)
  }
  static func path(_ p: [CGPoint], color: UIColor, stroke: UIColor? = nil, width: CGFloat = 1) {
    guard let first = p.first else { return }
    let line = UIBezierPath()
    line.move(to: first)
    for v in p.dropFirst() { line.addLine(to: v) }
    line.close()
    color.setFill()
    line.fill()
    if let stroke {
      line.lineWidth = width
      stroke.setStroke()
      line.stroke()
    }
  }
  static func line(_ a: CGPoint, _ b: CGPoint, _ color: UIColor, _ size: CGFloat) {
    let line = UIBezierPath()
    line.move(to: a)
    line.addLine(to: b)
    line.lineWidth = size
    color.setStroke()
    line.stroke()
  }
  static func plan(_ input: Survey, photos: Bool = false) -> UIImage {
    let size = CGSize(width: 1600, height: 1600)
    let survey = input.fitted
    let map = PlanMap(size, input)
    return render(1600, 1600) { c in
      UIColor.white.setFill()
      c.fill(CGRect(origin: .zero, size: size))
      let grid = max(30, map.scale)
      var x: CGFloat = 800.truncatingRemainder(dividingBy: grid)
      while x < 1600 {
        line(CGPoint(x: x, y: 0), CGPoint(x: x, y: 1600), Ink.pale, 2)
        line(CGPoint(x: 0, y: x), CGPoint(x: 1600, y: x), Ink.pale, 2)
        x += grid
      }
      for (i, r) in survey.rooms.enumerated() {
        for poly in r.floors {
          path(poly.map(map.pt), color: UIColor(hex: i % 2 == 0 ? 0xEDF3F8 : 0xF9F1E7))
        }
        for p in r.parts where !p.aperture && p.kind != "wall" {
          let b = Block(part: p, center: p.center, size: P(p.width, p.depth, p.height))
          path(
            b.corners.prefix(4).map(map.pt), color: Ink.material(p).withAlphaComponent(0.33),
            stroke: .white, width: 3)
        }
      }
      var labels = [CGRect]()
      func reserve(_ point: CGPoint, _ width: CGFloat, _ height: CGFloat) -> Bool {
        let rect = CGRect(
          x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
        guard CGRect(origin: .zero, size: size).contains(rect),
          !labels.contains(where: { $0.intersects(rect) })
        else { return false }
        labels.append(rect)
        return true
      }
      var names = [(String, CGPoint)]()
      for area in survey.areas {
        let center = map.pt(area.center)
        let title = String(area.name.prefix(18))
        let width =
          (title as NSString).size(withAttributes: [.font: UIFont.boldSystemFont(ofSize: 28)]).width
          + 30
        for dy: CGFloat in [0, -46, 46, -92, 92] {
          let at = CGPoint(x: center.x, y: center.y + dy)
          if reserve(at, width, 44) {
            names.append((title, at))
            break
          }
        }
      }
      for r in survey.rooms {
        for p in r.walls {
          line(map.pt(p.start), map.pt(p.end), p.confidence == "low" ? Ink.accent : Ink.navy, 14)
        }
      }
      for r in survey.rooms {
        for p in r.parts where p.aperture {
          line(map.pt(p.start), map.pt(p.end), .white, 18)
          line(
            map.pt(p.start), map.pt(p.end),
            p.kind == "window" ? UIColor(hex: 0x4080A8) : Ink.accent, 6)
        }
        if survey.areas.isEmpty {
          let center = map.pt(r.bounds.center)
          text(r.name, center, 44, bold: true, background: true)
          text(
            String(format: "%.1f m²", r.area), CGPoint(x: center.x, y: center.y + 54), 36, Ink.blue,
            background: true)
        }
        for wall in r.walls where CGFloat(wall.width) * map.scale > 95 {
          var side = wall.side
          if dot(side, wall.center - r.bounds.center) < 0 { side = -side }
          let point = map.pt(wall.center + side * Float(54 / map.scale))
          let horizontal = abs(LayoutFit.rotate(wall.axis, -map.yaw).x) > 0.7
          if !reserve(point, horizontal ? 172 : 61, horizontal ? 61 : 172) { continue }
          c.saveGState()
          c.translateBy(x: point.x, y: point.y)
          var angle = map.yaw - atan2(wall.axis.y, wall.axis.x)
          if angle > .pi / 2 { angle -= .pi }
          if angle < -.pi / 2 { angle += .pi }
          c.rotate(by: CGFloat(angle))
          text(metres(wall.width), .zero, 39, background: true)
          c.restoreGState()
        }
      }
      for (name, center) in names { text(name, center, 28, Ink.navy, bold: true, background: true) }
      for link in survey.analysis?.crossings ?? [] where link.confirmed == nil {
        text("?", map.pt(link.center), 36, Ink.accent, bold: true, background: true)
      }
      if photos {
        for s in survey.curated {
          let a = map.pt(s.position)
          let b = map.pt(s.position + s.direction * Float(68 / map.scale))
          line(a, b, Ink.accent, 8)
          text(s.id, a, 25, Ink.navy, bold: true, background: true)
        }
      }
    }
  }
  static func doll(
    _ input: Survey, angle: Float = -0.56, width: CGFloat = 1400, opaque: Bool = false
  )
    -> UIImage
  {
    let s = input.fitted
    let right = P(cos(angle), sin(angle), 0)
    let front = P(-sin(angle), cos(angle), 0)
    let b = s.bounds
    let h = width * 0.74
    func raw(_ p: P) -> CGPoint {
      let a = p - b.center
      return CGPoint(x: CGFloat(dot(right, a)), y: CGFloat(-dot(front, a) * 0.61 - a.z * 0.79))
    }
    let blocks = s.rooms.flatMap(\.blocks)
    let points = (s.rooms.flatMap(\.floors).flatMap { $0 } + blocks.flatMap(\.corners)).map(raw)
    let box = points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
    let scale = min(width / max(box.width, 1), h / max(box.height, 1)) * 0.9
    func point(_ p: P) -> CGPoint {
      let q = raw(p)
      return CGPoint(x: width / 2 + (q.x - box.midX) * scale, y: h / 2 + (q.y - box.midY) * scale)
    }
    return render(width, h) { c in
      if opaque {
        Ink.pale.setFill()
        c.fill(CGRect(x: 0, y: 0, width: width, height: h))
      }
      c.setLineJoin(.round)
      c.saveGState()
      c.setShadow(
        offset: CGSize(width: 0, height: width * 0.026), blur: width * 0.042,
        color: Ink.navy.withAlphaComponent(0.27).cgColor)
      for r in s.rooms {
        for floor in r.floors {
          path(
            floor.map(point), color: UIColor(hex: 0xA1B2BD),
            stroke: Ink.navy.withAlphaComponent(0.24), width: width * 0.01)
        }
      }
      c.restoreGState()
      for room in s.rooms {
        for floor in room.floors {
          for i in floor.indices {
            let a = floor[i]
            let b = floor[(i + 1) % floor.count]
            let v = P(0, 0, 0.15)
            path([a, b, b - v, a - v].map(point), color: UIColor(hex: 0x869DAF))
          }
          path(
            floor.map(point), color: UIColor(hex: 0xE8DDC9), stroke: .white, width: width * 0.002)
        }
      }
      let ordered = blocks.sorted { dot($0.center, front) > dot($1.center, front) }
      for var block in ordered {
        let wall = block.part.kind == "wall" || block.part.kind == "window"
        if wall && cutAway(block.part, b, front) {
          if block.center.z - block.size.z / 2 > b.low.z + 0.35 { continue }
          block.center.z = block.center.z - block.size.z / 2 + 0.14
          block.size.z = 0.28
        }
        if wall && block.part.kind == "wall" { block.size.y = max(block.size.y, 0.14) }
        let a = block.corners.map(point)
        let color = Ink.material(block.part)
        func face(_ ii: [Int], _ shade: CGFloat, _ light: Bool = false) {
          let poly = ii.map { a[$0] }
          path(
            poly, color: color, stroke: Ink.navy.withAlphaComponent(0.09), width: width * 0.00085)
          path(poly, color: (light ? UIColor.white : Ink.navy).withAlphaComponent(shade))
        }
        if dot(block.part.axis, front) > 0 {
          face([0, 3, 7, 4], 0.29)
        } else {
          face([1, 2, 6, 5], 0.29)
        }
        if dot(block.part.side, front) > 0 {
          face([0, 1, 5, 4], 0.11)
        } else {
          face([3, 2, 6, 7], 0.11)
        }
        face([4, 5, 6, 7], wall ? 0.64 : 0.1, true)
      }
    }
  }
  static func thumbnail(_ url: URL, size: Int = 1000) -> UIImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let cg = CGImageSourceCreateThumbnailAtIndex(
        src, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: size,
        ] as CFDictionary)
    else { return nil }
    // Some camera JPEGs lose the orientation tag. A captured landscape raster
    // still uses sensor axes. Compact derivatives and transformed thumbnails are upright.
    if cg.width > cg.height && url.deletingLastPathComponent().lastPathComponent == "photos" {
      let image = UIImage(cgImage: cg, scale: 1, orientation: .right)
      let size = CGSize(width: cg.height, height: cg.width)
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      return UIGraphicsImageRenderer(size: size, format: format).image { _ in
        image.draw(in: CGRect(origin: .zero, size: size))
      }
    }
    return UIImage(cgImage: cg)
  }
  static func sheet(_ shots: [Shot], base: URL) -> UIImage {
    let rows = (shots.count + 2) / 3
    return render(1536, CGFloat(660 * rows)) { ctx in
      UIColor.white.setFill()
      ctx.fill(CGRect(x: 0, y: 0, width: 1536, height: 660 * rows))
      for (i, s) in shots.enumerated() {
        let x = CGFloat(i % 3 * 512 + 256)
        let y = CGFloat(i / 3 * 660 + 306)
        if let image = thumbnail(base.appendingPathComponent(s.file), size: 750) {
          let k = min(480 / image.size.width, 576 / image.size.height)
          image.draw(
            in: CGRect(
              x: x - image.size.width * k / 2, y: y - image.size.height * k / 2,
              width: image.size.width * k, height: image.size.height * k))
        }
        text(
          "\(s.areaID ?? s.room)   ·   \(s.id)   ·   \(Int(s.time))s", CGPoint(x: x, y: y + 316),
          27, bold: true
        )
      }
    }
  }
}
func cutAway(_ wall: Part, _ b: Bounds, _ view: P) -> Bool {
  let normal = wall.side
  let extent = abs(normal.x * b.size.x) + abs(normal.y * b.size.y)
  let d = dot(wall.center - b.center, normal)
  return abs(d) > extent * 0.34 && dot(normal, view) * d < -0.025
}
