import Foundation
import UIKit
import Vision
import simd

struct Evidence: Codable, Hashable {
  var part: String
  var cells: [Int]
  var verified: Int
  var fraction: Float
  var crop: [Float]  // upright min x, min y, width, height
}
struct SurfaceQuality: Codable, Hashable {
  var part: String
  var fraction: Float
  var views: Int
  var depthHits: Int
  var sufficient: Bool
}
struct RepeatCheck: Codable, Hashable {
  var reference, revisit, feature: String
  var center: P
  var delta: Float
  var cells: Int
  var flagged: Bool { abs(delta) >= 0.075 && cells >= (feature == "floor" ? 18 : 24) }
  var message: String {
    "\(feature == "floor" ? "Floor" : "Wall") differs by \(Int((abs(delta)*100).rounded())) cm near \(revisit). Revisit a corner and check dimensions."
  }
}

struct DepthFrame {
  var w, h: Int
  var depth: [Float]
  var confidence: [UInt8]
  var origin, x, y, z: P
  var fx, fy, cx, cy: Float
  init?(_ s: Shot, base: URL) {
    guard let px = s.depthPixels, px.count == 2, px[0] > 0, px[1] > 0, let file = s.depth,
      let raw = try? Data(contentsOf: base.appendingPathComponent(file)),
      raw.count == px[0] * px[1] * 4
    else { return nil }
    w = px[0]
    h = px[1]
    depth = raw.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    if let key = s.confidenceMap, let c = try? Data(contentsOf: base.appendingPathComponent(key)),
      c.count == raw.count / 4
    {
      confidence = Array(c)
    } else {
      confidence = Array(repeating: 1, count: raw.count / 4)
    }
    origin = s.position
    x = P(s.pose[0], s.pose[1], s.pose[2])
    y = P(s.pose[4], s.pose[5], s.pose[6])
    z = s.direction
    let u = Float(w) / Float(s.pixels[0])
    let v = Float(h) / Float(s.pixels[1])
    fx = s.intrinsics[0] * u
    fy = s.intrinsics[1] * v
    cx = s.intrinsics[2] * u
    cy = s.intrinsics[3] * v
  }
  func point(_ i: Int, _ j: Int) -> P {
    let ray = z + x * ((Float(i) - cx) / fx) + y * ((cy - Float(j)) / fy)
    return origin + ray * depth[j * w + i]
  }
  func observed(_ u: Float, _ v: Float) -> Float? {
    let i = Int(u * Float(w))
    let j = Int(v * Float(h))
    guard i > 0, i < w - 1, j > 0, j < h - 1 else { return nil }
    let k = j * w + i
    let values = [k, k - 1, k + 1, k - w, k + w].compactMap { n -> Float? in
      let d = depth[n]
      return confidence[n] > 0 && d.isFinite && d > 0.15 && d < 8 ? d : nil
    }.sorted()
    return values.count >= 3 ? values[values.count / 2] : nil
  }
}
extension Shot {
  func match(_ part: Part, in room: Room, depth: DepthFrame?) -> Evidence? {
    let wall = part.kind == "wall"
    let architectural = wall || part.aperture
    let columns = wall ? min(12, max(3, Int(ceil(part.width / 0.73)))) : 3
    let rows = architectural ? 3 : 2
    let horizontal = P(pose[0], pose[1], pose[2])
    let vertical = P(pose[4], pose[5], pose[6])
    let holes = wall ? room.parts.filter { $0.parent == part.id && $0.aperture } : []
    let side: Float = dot(part.side, position - part.center) < 0 ? -1 : 1
    let face = part.center + part.side * (part.depth * 0.44 * side)
    var good = 0
    var cells = [Int]()
    var minX: Float = 1
    var minY: Float = 1
    var maxX: Float = 0
    var maxY: Float = 0
    for i in 0..<columns {
      let center = face + part.axis * (((Float(i) + 0.5) / Float(columns) - 0.5) * part.width)
      for j in 0..<rows {
        let p = center + P(0, 0, ((Float(j) + 0.5) / Float(rows) - 0.5) * part.height)
        let ray = p - position
        let d = dot(ray, direction)
        guard d > 0.16, d < 9 else { continue }
        let u = (intrinsics[0] * dot(ray, horizontal) / d + intrinsics[2]) / Float(pixels[0])
        let v = (intrinsics[3] - intrinsics[1] * dot(ray, vertical) / d) / Float(pixels[1])
        guard u > 0.015, v > 0.015, u < 0.985, v < 0.985 else { continue }
        if holes.contains(where: { $0.inside(p) }) { continue }
        if architectural && abs(dot(part.side, normalize(ray))) < 0.105 { continue }
        let observed = depth?.observed(u, v)
        let tolerance =
          max(0.18, 0.048 * d) + (architectural ? 0 : max(part.width, part.depth) * 0.4)
        if let observed, observed < d - tolerance { continue }
        if room.barrier(position, p, skipping: part.parent ?? part.id) != nil { continue }
        if let observed, abs(observed - d) < tolerance { good += 1 }
        cells.append(i * rows + j)
        minX = min(minX, 1 - v)
        maxX = max(maxX, 1 - v)
        minY = min(minY, u)
        maxY = max(maxY, u)
      }
    }
    guard cells.count >= (part.aperture ? 1 : 2) else { return nil }
    // Missing returns, including glass, may still provide useful photographic context.
    let loX = max(0, minX - 0.09)
    let loY = max(0, minY - 0.09)
    let crop = [loX, loY, min(1, maxX + 0.09) - loX, min(1, maxY + 0.09) - loY]
    return Evidence(
      part: part.id, cells: cells, verified: good,
      fraction: Float(cells.count) / Float(rows * columns), crop: crop)
  }
}

struct Visit {
  var time: Double
  var id: String
  var height: Float
  var center: P
}
struct Cell: Hashable {
  var x, y: Int
  init(_ pos: P, _ size: Float = 0.2) {
    x = Int(floor(pos.x / size))
    y = Int(floor(pos.y / size))
  }
}
struct Bucket {
  var total: Float = 0
  var n: Int = 0
  var square: Float = 0
  mutating func add(_ v: Float) {
    total += v
    square += v * v
    n += 1
  }
  var mean: Float { total / Float(n) }
  var tight: Bool { n >= 3 && square / Float(n) - mean * mean < 0.0016 }
}

final class SurveyEngine: @unchecked Sendable {
  // A single capture task owns the live instance. The final pass builds its own index.
  let base: URL
  var surfaces = [String: Set<Int>]()
  var counts = [String: Int]()
  var hits = [String: Int]()
  var ceilings = [Cell: P]()
  var visits = [String: [Cell: Visit]]()
  var drift = [RepeatCheck]()
  var resweep = ""
  var lastWarning: Double = -100
  var points: CloudWriter?
  init(_ base: URL) { self.base = base }
  func quality(_ p: Part) -> SurfaceQuality {
    let columns = p.kind == "wall" ? min(12, max(3, Int(ceil(p.width / 0.73)))) : 3
    let f = Float(surfaces[p.id]?.count ?? 0) / Float(3 * columns)
    let views = counts[p.id] ?? 0
    let needed = p.width > 3.2 ? 2 : 1
    let ok = f >= (p.aperture ? 0.21 : 0.32) && views >= needed
    return SurfaceQuality(
      part: p.id, fraction: f, views: views, depthHits: hits[p.id] ?? 0, sufficient: ok)
  }
  func inspect(_ input: Shot, room: Room?, live: Bool = false) -> Shot {
    var s = input
    let frame = DepthFrame(s, base: base)
    if let room {
      var list = [Evidence]()
      for part in room.parts where !live || part.aperture || part.kind == "wall" {
        if let e = s.match(part, in: room, depth: frame) {
          list.append(e)
          surfaces[e.part, default: []].formUnion(e.cells)
          hits[e.part, default: 0] += e.verified
          counts[e.part, default: 0] += 1
        }
      }
      s.evidence = list
      s.surfaces = list.map(\.part)
    }
    if let f = frame {
      let floorZ =
        room?.floors.first?.first?.z ?? room?.walls.first?.bottom ?? (s.position.z - 1.45)
      let rgb =
        points != nil ? PhotoAnalysis.rgb(base.appendingPathComponent(s.file), f.w, f.h) : nil
      var floorCells = [Cell: Bucket]()
      var upper = [Cell: Bucket]()
      var wallCells = [String: [Cell: Bucket]]()
      let walls = (room?.walls ?? []).filter {
        surfaces[$0.id] != nil && abs(dot(input.position - $0.center, $0.side)) < 4.5
      }
      let strideSize = live ? 4 : 3
      for j in stride(from: 1, to: f.h - 2, by: strideSize) {
        for i in stride(from: 1, to: f.w - 2, by: strideSize) {
          let k = j * f.w + i
          let d = f.depth[k]
          guard f.confidence[k] >= (s.confidenceMap == nil ? 1 : 2), d > 0.17, d < 5.4 else {
            continue
          }
          let v = f.point(i, j)
          if let points { points.append(v, rgb, k) }
          let rel = v.z - floorZ
          let normal = cross(f.point(i + 2, j) - v, f.point(i, j + 2) - v)
          let length = simd_length(normal)
          guard length > 0.000001 else { continue }
          if abs(normal.z) > length * 0.88 {
            if abs(rel) < 0.24 { floorCells[Cell(v), default: Bucket()].add(rel) }
            if rel > 2.12, rel < 5.1, v.z > s.position.z + 0.57 {
              upper[Cell(v, 0.45), default: Bucket()].add(rel)
            }
          } else if abs(normal.z) < length * 0.22 && i % 2 == 1 && j % 2 == 1 {
            for wall in walls where abs(dot(wall.side, normal)) > length * 0.9 {
              let residual = dot(v - wall.center, wall.side)
              guard abs(residual) < 0.22, wall.inside(v) else { continue }
              let local = P(dot(v - wall.start, wall.axis), rel, 0)
              let suffix = dot(s.position - wall.center, wall.side) > 0 ? "+" : "-"
              wallCells[wall.id + suffix, default: [:]][Cell(local, 0.32), default: Bucket()].add(
                residual)
              break
            }
          }
        }
      }
      var n = 0
      for (cell, b) in upper where b.tight {
        n += 1
        ceilings[cell] = P(
          (Float(cell.x) + 0.5) * 0.45, (Float(cell.y) + 0.5) * 0.45, floorZ + b.mean)
      }
      s.ceilingCells = n
      compare(floorCells, feature: "floor", shot: s, floorZ: floorZ)
      for (id, cells) in wallCells {
        compare(
          cells, feature: id, shot: s, floorZ: floorZ,
          wall: walls.first { $0.id == String(id.dropLast()) })
      }
      var ranges = [Float]()
      for i in 1...5 {
        for j in 1...5 {
          if let d = f.observed(Float(i) / 6, Float(j) / 6) { ranges.append(d) }
        }
      }
      if ranges.count >= 6 {
        ranges.sort()
        let median = ranges[ranges.count / 2]
        let spread = ranges[3 * ranges.count / 4] - ranges[ranges.count / 4]
        s.contextScore =
          min(1.1, median / 3.6) + min(spread * 0.4, 0.55)
          - (median < 1.05 || spread < 0.12 ? 1.4 : 0)
      }
      if let distance = f.observed(0.5, 0.5) {
        s.subject = s.position + s.direction * min(2.8, distance)
      }
    }
    return s
  }
  func compare(
    _ cells: [Cell: Bucket], feature: String, shot: Shot, floorZ: Float = 0, wall: Part? = nil
  ) {
    var pairs = [(Float, Visit, Cell)]()
    for (cell, v) in cells where v.tight {
      if let old = visits[feature]?[cell] {
        if shot.time - old.time > 20 { pairs.append((v.mean - old.height, old, cell)) }
      } else {
        visits[feature, default: [:]][cell] = Visit(
          time: shot.time, id: shot.id, height: v.mean, center: shot.position)
      }
    }
    guard pairs.count >= 8 else { return }
    pairs.sort { $0.0 < $1.0 }
    let shift = pairs[pairs.count / 2].0
    let cohort = pairs.filter { abs($0.0 - shift) < 0.025 }
    let cx = cohort.reduce(0) { $0 + $1.2.x } / cohort.count
    let cy = cohort.reduce(0) { $0 + $1.2.y } / cohort.count
    func radius(_ c: Cell) -> Int { abs(c.x - cx) + abs(c.y - cy) }
    let (_, match, cell) = cohort.min { radius($0.2) < radius($1.2) }!
    let u = Float(cell.x) + 0.5
    let v = Float(cell.y) + 0.5
    var location = P(u * 0.2, v * 0.2, floorZ)
    if let wall {
      location = wall.start + wall.axis * (u * 0.32)
      location.z = floorZ + v * 0.32
    }
    guard pairs[3 * pairs.count / 4].0 - pairs[pairs.count / 4].0 < 0.065 else { return }
    let item = RepeatCheck(
      reference: match.id, revisit: shot.id, feature: feature, center: location, delta: shift,
      cells: pairs.count)
    if let i = drift.firstIndex(where: {
      $0.feature == feature && $0.flagged == item.flagged
        && AreaFinder.distance($0.center, item.center) < 4.0
    }) {
      if drift[i].cells < item.cells { drift[i] = item }
    } else {
      drift.append(item)
    }
    if item.flagged {
      lastWarning = shot.time
      resweep =
        "\(feature == "floor" ? "Floor" : "Wall") shifted \(Int((abs(shift)*100).rounded())) cm. Slowly rescan this corner."
    }
  }
  func ceilingNearby(_ pos: P) -> Bool {
    ceilings.values.lazy.filter { AreaFinder.distance($0, pos) < 3 }.prefix(7).count >= 7
  }
  static func analyze(_ input: Survey, base: URL, makeCloud: Bool = true) -> Survey {
    var s = input
    let engine = SurveyEngine(base)
    if makeCloud { engine.points = try? CloudWriter(base) }
    for i in s.shots.indices {
      let shot = s.shots[i]
      let room = s.rooms.first { $0.id == shot.room }
      s.shots[i] = autoreleasepool {
        var v = engine.inspect(shot, room: room)
        v.visualPenalty = PhotoAnalysis.penalty(base.appendingPathComponent(v.file))
        return v
      }
    }
    var a = Analysis()
    a.layout = LayoutFit.solve(s.rooms)
    a.ceilingMap = engine.ceilings.values.sorted { $0.x == $1.x ? $0.y < $1.y : $0.x < $1.x }
    a.drift = engine.drift
    a.quality = s.parts.filter { $0.aperture || $0.kind == "wall" }.map { engine.quality($0) }
    a.weakParts = a.quality.filter { !$0.sufficient }.map(\.part)
    if let cloud = engine.points {
      do { a.cloudPoints = try cloud.finish() } catch {
        s.issues.append("Depth cloud incomplete. Individual depth maps are preserved.")
      }
    } else if makeCloud {
      s.issues.append("Depth cloud unavailable. Inspect the individual maps.")
    }
    s.analysis = a
    AreaFinder.infer(&s)
    return s
  }
}

enum PhotoAnalysis {
  static func rgb(_ url: URL, _ width: Int, _ height: Int) -> [UInt8]? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let im = CGImageSourceCreateThumbnailAtIndex(
        src, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ] as CFDictionary)
    else { return nil }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let ok = bytes.withUnsafeMutableBytes { buf -> Bool in
      guard
        let c = CGContext(
          data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
      else { return false }
      c.draw(im, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return ok ? bytes : nil
  }
  static func penalty(_ file: URL) -> Float {
    guard let rgb = rgb(file, 48, 36) else { return 4 }
    var clipped = 0
    var skinEdge = 0
    for i in 0..<(48 * 36) {
      let r = Int(rgb[i * 4])
      let g = Int(rgb[i * 4 + 1])
      let b = Int(rgb[i * 4 + 2])
      if min(r, g, b) > 245 || max(r, g, b) < 14 { clipped += 1 }
      if (i % 48 < 6 || i % 48 >= 42 || i / 48 < 5 || i / 48 > 30) && r > g + 44 && r > b + 43
        && g < 151
      {
        skinEdge += 1
      }
    }
    let brightness = (0..<(48 * 36)).map { Int(rgb[4 * $0 + 1]) }.sorted()
    let contrast = brightness[1555] - brightness[172]
    var score = (contrast < 40 ? Float(1.7) : 0) + Float(clipped) / 410 + (skinEdge > 190 ? 0.9 : 0)
    if let im = Draw.thumbnail(file, size: 640)?.cgImage {
      let faces = VNDetectFaceRectanglesRequest()
      let people = VNDetectHumanRectanglesRequest()
      people.upperBodyOnly = true
      let handler = VNImageRequestHandler(cgImage: im, options: [:])
      try? handler.perform([faces, people])
      if !(faces.results ?? []).isEmpty
        || (people.results ?? []).contains(where: { $0.confidence > 0.55 })
      {
        score += 7
      }
    }
    return score
  }
}
