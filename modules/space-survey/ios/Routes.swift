import Foundation
import simd

struct RouteCrossing: Codable, Hashable, Identifiable {
  var id: String
  var room: String
  var wall: String
  var center: P
  var times: [Double]
  var photos: [String]
  var confirmed: Bool?
}

struct RecordedFrame {
  let index: Int
  let frame: FrameInfo
  var position: P { P(frame.pose[12], frame.pose[13], frame.pose[14]) }
  static func read(_ base: URL) -> [RecordedFrame] {
    let url = base.appendingPathComponent("video_frames.jsonl")
    guard let file = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
    let decoder = JSONDecoder()
    return file.split(separator: 10).enumerated().compactMap { i, row in
      guard let f = try? decoder.decode(FrameInfo.self, from: Data(row)), f.pose.count == 16,
        f.time.isFinite
      else { return nil }
      return RecordedFrame(index: i, frame: f)
    }
  }
}

enum RouteAnalysis {
  // Require clean approaches from both sides, well apart in time. Never infer a width from a camera path.
  static func crossings(_ s: Survey, frames: [RecordedFrame]) -> [RouteCrossing] {
    var results = [RouteCrossing]()
    for room in s.rooms {
      let route = frames.filter { $0.frame.room == room.id }
      let known = room.parts.filter { $0.kind == "door" || $0.kind == "opening" }
      guard route.count >= 3 else { continue }
      for wall in room.walls where !wall.approxCurve && wall.width > 0.42 {
        var hits = [(P, Double, Bool)]()
        var previous: Int?
        for i in route.indices {
          let cur = route[i]
          guard cur.frame.tracking else {
            previous = nil
            continue
          }
          if i > 0
            && (cur.frame.time - route[i - 1].frame.time > 0.35
              || distance(cur.position, route[i - 1].position) > 0.36)
          {
            previous = nil
          }
          let d = dot(cur.position - wall.center, wall.side)
          guard abs(d) > 0.17 else { continue }
          defer { previous = i }
          guard let j = previous, cur.frame.time - route[j].frame.time < 6,
            d * dot(route[j].position - wall.center, wall.side) < 0
          else { continue }
          for k in (j + 1)...i {
            let p = route[k - 1]
            let q = route[k]
            let a = dot(p.position - wall.center, wall.side)
            let b = dot(q.position - wall.center, wall.side)
            if a * b > 0 || abs(a - b) < 0.00001 { continue }
            let frac = a / (a - b)
            let v = p.position + (q.position - p.position) * frac
            guard wall.inside(v),
              !known.contains(where: {
                abs(dot(v - $0.center, $0.side)) < 0.22
                  && abs(dot(v - $0.center, $0.axis)) < $0.width / 2 + 0.14
              })
            else { break }
            hits.append((v, p.frame.time + (q.frame.time - p.frame.time) * Double(frac), d > 0))
            break
          }
        }
        var consumed = Set<Int>()
        for j in hits.indices where !consumed.contains(j) {
          let near = hits.indices.filter {
            !consumed.contains($0) && AreaFinder.distance(hits[$0].0, hits[j].0) < 0.85
          }
          guard near.contains(where: { hits[$0].2 != hits[j].2 && abs(hits[$0].1 - hits[j].1) > 3 })
          else { continue }
          consumed.formUnion(near)
          let center = near.reduce(P.zero) { $0 + hits[$1].0 } / Float(near.count)
          let times = near.map { hits[$0].1 }
          let views = s.shots.filter { $0.room == room.id }
          var photos = [String]()
          for t in times {
            for sign in [-1.0, 1.0] {
              let pool = views.filter {
                let dt = ($0.time - t) * sign
                return dt > 0 && dt < 4
              }
              if let best = pool.min(by: { penalty($0, t) < penalty($1, t) }) {
                photos.append(best.id)
              }
            }
          }
          results.append(
            RouteCrossing(
              id: "inferred-\(wall.id)-\(j)", room: room.id, wall: wall.id, center: center,
              times: times, photos: photos))
        }
      }
    }
    return results
  }
  static func penalty(_ shot: Shot, _ t: Double) -> Float {
    abs(Float(shot.time - t)) * 0.25 + (shot.visualPenalty ?? 0) - shot.score
      + (shot.surfaces.isEmpty ? 0.8 : 0)
  }
}
