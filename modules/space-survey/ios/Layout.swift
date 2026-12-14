import Foundation
import simd

// Fit a common building frame without changing the survey origin, poses or LiDAR samples.
struct LayoutFit: Codable, Hashable {
  var yaw: Float
  var rooms: [Room]
  var adjustedWalls: Int
  var maxShift: Float
  var area: Float { rooms.reduce(0) { $0 + $1.area } }
  static func rotate(_ p: P, _ theta: Float) -> P {
    let c = cos(theta)
    let s = sin(theta)
    return P(c * p.x - s * p.y, s * p.x + c * p.y, p.z)
  }
  static func solve(_ raw: [Room]) -> LayoutFit {
    let walls = raw.flatMap(\.walls).filter { !$0.approxCurve && $0.width > 0.2 }
    var sums = P.zero
    for w in walls {
      let phi = 4 * atan2(w.axis.y, w.axis.x)
      sums += P(cos(phi), sin(phi), 0) * min(w.width, 8)
    }
    let yaw = atan2(sums.y, sums.x) / 4
    func local(_ p: P) -> P { rotate(p, -yaw) }
    func world(_ p: P) -> P { rotate(p, yaw) }
    func major(_ a: P) -> Int { abs(a.x) > abs(a.y) ? 0 : 1 }
    // Cluster coincident wall lines and share their intercepts at junctions.
    var rails = [[Float]](repeating: [], count: 2)
    for k in 0...1 {
      let lines = walls.filter { abs(local($0.axis)[k]) < 0.175 }.map {
        (local($0.center)[k], $0.width)
      }.sorted { $0.0 < $1.0 }
      var i = 0
      while i < lines.count {
        let start = lines[i].0
        var total: Float = 0
        var weight: Float = 0
        while i < lines.count && lines[i].0 - start < 0.075 {
          total += lines[i].0 * lines[i].1
          weight += lines[i].1
          i += 1
        }
        rails[k].append(total / weight)
      }
    }
    func snap(_ v: Float, _ k: Int, _ tolerance: Float) -> Float {
      guard let best = rails[k].min(by: { abs($0 - v) < abs($1 - v) }), abs(best - v) < tolerance
      else { return v }
      return best
    }
    var adjusted = 0
    var delta: Float = 0
    let rooms = raw.map { source -> Room in
      var r = source
      for i in r.parts.indices where r.parts[i].kind == "wall" && !r.parts[i].approxCurve {
        var w = r.parts[i]
        let axis = local(w.axis)
        let k = major(axis)
        let h = 1 - k
        guard abs(axis[h]) < 0.175 else { continue }
        var a = local(w.start)
        var b = local(w.end)
        let fixed = snap((a[h] + b[h]) / 2, h, 0.078)
        a[h] = fixed
        b[h] = fixed
        a[k] = snap(a[k], k, 0.115)
        b[k] = snap(b[k], k, 0.115)
        guard abs(b[k] - a[k]) > 0.04 else { continue }
        let shift = max(distance(world(a), w.start), distance(world(b), w.end))
        delta = max(delta, shift)
        if shift > 0.0001 { adjusted += 1 }
        w.center = world((a + b) / 2)
        w.width = abs(b[k] - a[k])
        w.axis = world(normalize(flat(b - a)))
        w.corners = w.corners.map { v in
          var t = local(v)
          t[h] = fixed
          t[k] = snap(t[k], k, 0.115)
          return world(t)
        }
        r.parts[i] = w
      }
      let runs = r.walls
      for i in r.parts.indices where r.parts[i].aperture {
        var a = r.parts[i]
        guard let w = runs.first(where: { $0.id == a.parent }), !w.approxCurve else { continue }
        let side = w.side
        a.center -= side * dot(a.center - w.center, side)
        a.axis = dot(a.axis, w.axis) < 0 ? -w.axis : w.axis
        a.corners = a.corners.map { $0 - side * dot($0 - w.center, side) }
        r.parts[i] = a
      }
      r.floors = source.floors.map { poly in
        let ring = poly.map(local)
        guard ring.count > 2 else { return poly }
        var points = ring
        // Constrain whole collinear chains at once, including chains across the ring origin.
        for k in 0...1 {
          var parent = Array(ring.indices)
          for i in ring.indices {
            let j = (i + 1) % ring.count
            let d = flat(ring[j] - ring[i])
            if abs(d[k]) < 0.175 * length(d) {
              let from = parent[j]
              let to = parent[i]
              for t in parent.indices where parent[t] == from { parent[t] = to }
            }
          }
          for group in Dictionary(grouping: ring.indices, by: { parent[$0] }).values
          where group.count > 1 {
            let v = group.reduce(Float(0)) { $0 + ring[$1][k] } / Float(group.count)
            let fixed = snap(v, k, 0.10)
            for i in group { points[i][k] = fixed }
          }
        }
        var clean = [P]()
        for p in points where clean.last.map({ distance(p, $0) > 0.005 }) ?? true {
          clean.append(p)
        }
        if clean.count > 2 && distance(clean.first!, clean.last!) < 0.005 { clean.removeLast() }
        let aligned = clean.map(world)
        guard aligned.count >= 3,
          abs(polygonArea(aligned) - polygonArea(poly)) < max(0.2, abs(polygonArea(poly)) * 0.07),
          !triangles(aligned).isEmpty
        else { return poly }
        return aligned
      }
      return r
    }
    return LayoutFit(yaw: yaw, rooms: rooms, adjustedWalls: adjusted, maxShift: delta)
  }
}

extension Survey {
  var fitted: Survey {
    guard let fit = analysis?.layout else { return self }
    var v = self
    v.rooms = fit.rooms
    for link in analysis?.crossings ?? [] where link.confirmed == true {
      guard let i = v.rooms.firstIndex(where: { $0.id == link.room }),
        let w = v.rooms[i].walls.first(where: { $0.id == link.wall })
      else { continue }
      let width = min(0.9, w.width)
      let u = min(w.width - width / 2, max(width / 2, dot(link.center - w.start, w.axis)))
      let center = w.start + w.axis * u
      let height = min(2.1, w.height)
      v.rooms[i].parts.append(
        Part(
          id: link.id, kind: "opening", center: P(center.x, center.y, w.bottom + height / 2),
          width: width, depth: 0, height: height, axis: w.axis, confidence: "inferred", parent: w.id
        ))
    }
    return v
  }
}
