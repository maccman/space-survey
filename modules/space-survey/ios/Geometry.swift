import Foundation
import RoomPlan
import simd

extension Room {
  init(_ r: CapturedRoom, id: String, name: String) {
    func point(_ p: P, _ t: simd_float4x4) -> P { surveyPoint(xyz(t * SIMD4<Float>(p, 1))) }
    let floors = r.floors.map { f in
      f.polygonCorners.map { point($0, f.transform) }
    }.filter { $0.count > 2 }
    var parts: [Part] = []
    for (kind, items) in [
      ("wall", r.walls), ("door", r.doors), ("window", r.windows), ("opening", r.openings),
    ] {
      for f in items {
        let a = flat(surveyPoint(xyz(f.transform.columns.0)))
        guard simd_length(a) > 0.01 else { continue }
        let corners = f.polygonCorners.map { point($0, f.transform) }
        parts.append(
          Part(
            id: f.identifier.uuidString, kind: kind, center: point(.zero, f.transform),
            width: f.dimensions.x, depth: f.dimensions.z, height: f.dimensions.y,
            axis: normalize(a), confidence: String(describing: f.confidence),
            parent: f.parentIdentifier?.uuidString, corners: corners, approxCurve: f.curve != nil))
      }
    }
    for o in r.objects {
      let a = flat(surveyPoint(xyz(o.transform.columns.0)))
      guard length(a) > 0.01 else { continue }
      parts.append(
        Part(
          id: o.identifier.uuidString, kind: String(describing: o.category),
          center: point(.zero, o.transform), width: o.dimensions.x, depth: o.dimensions.z,
          height: o.dimensions.y, axis: normalize(a), confidence: String(describing: o.confidence)))
    }
    self.init(
      id: id, name: name, parts: parts, floors: floors,
      sections: r.sections.map {
        SurveySection(label: $0.label.rawValue, center: surveyPoint($0.center))
      })
  }
}

struct Block {
  let part: Part
  var center: P
  var size: P
  var facing: P { part.axis }
  var corners: [P] {
    let x = part.axis * size.x / 2
    let y = part.side * size.y / 2
    let z = P(0, 0, size.z / 2)
    let b = center - z
    let lower: [P] = [b - x - y, b + x - y, b + x + y, b - x + y]
    return lower + lower.map { $0 + z * 2 }
  }
}

extension Room {
  // Slice wall runs at every aperture, then retain only the solid vertical intervals.
  var blocks: [Block] {
    var output: [Block] = []
    for w in parts {
      if w.aperture {
        if w.kind == "window" {
          output.append(Block(part: w, center: w.center, size: P(w.width, 0.028, w.height)))
        }
        continue
      }
      if w.kind != "wall" {
        output.append(Block(part: w, center: w.center, size: P(w.width, w.depth, w.height)))
        continue
      }
      let holes = parts.filter { a in
        guard a.aperture else { return false }
        if a.parent == w.id { return true }
        return abs(dot(a.axis, w.axis)) > 0.98 && abs(dot(a.center - w.center, w.side)) < 0.12
          && abs(dot(a.center - w.center, w.axis)) < w.width / 2
      }
      let sections = holes.flatMap { h -> [Float] in
        let x = dot(h.center - w.start, w.axis)
        return [x - h.width / 2, x + h.width / 2].filter { $0 > 0 && $0 < w.width }
      }
      let cuts = ([Float(0), w.width] + sections).sorted()
      for (a, b) in zip(cuts, cuts.dropFirst()) where b - a > 0.001 {
        let mid = w.start + w.axis * ((a + b) / 2)
        let openings = holes.filter { abs(dot($0.center - mid, w.axis)) < $0.width / 2 }.sorted {
          $0.bottom < $1.bottom
        }
        var z = w.bottom
        func add(_ upper: Float) {
          if upper - z > 0.005 {
            output.append(
              Block(
                part: w, center: P(mid.x, mid.y, (z + upper) / 2), size: P(b - a, 0.085, upper - z))
            )
          }
        }
        for h in openings {
          add(min(w.top, h.bottom))
          z = max(z, h.top)
        }
        add(w.top)
      }
    }
    return output
  }
}

// Ear clipping preserves concave room footprints.
func triangles(_ polygon: [P]) -> [UInt32] {
  var remaining = Array(polygon.indices)
  if polygonArea(polygon) < 0 { remaining.reverse() }
  var result: [UInt32] = []
  func turn(_ a: P, _ b: P, _ c: P) -> Float { cross(b - a, c - a).z }
  while remaining.count >= 3 {
    let n = remaining.count
    for i in 0..<n {
      let a = remaining[(i + n - 1) % n]
      let b = remaining[i]
      let c = remaining[(i + 1) % n]
      let u = polygon[a]
      let v = polygon[b]
      let w = polygon[c]
      let angle = turn(u, v, w)
      if abs(angle) < 0.00001 {
        remaining.remove(at: i)
        break
      }
      if angle < 0 { continue }
      if remaining.contains(where: { j in
        if [a, b, c].contains(j) { return false }
        let p = polygon[j]
        return turn(u, v, p) >= 0 && turn(v, w, p) >= 0 && turn(w, u, p) >= 0
      }) {
        continue
      }
      result += [a, b, c].map { UInt32($0) }
      remaining.remove(at: i)
      break
    }
    if remaining.count == n { break }
  }
  return result
}
