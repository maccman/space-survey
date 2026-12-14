import Foundation
import simd

struct SurveySection: Codable, Hashable {
  var label: String
  var center: P
  var name: String {
    switch label {
    case "livingRoom": return "Living room"
    case "diningRoom": return "Dining room"
    case "unidentified": return "Area"
    default: return label.capitalized
    }
  }
}
struct SurveyArea: Codable, Hashable, Identifiable {
  var id: String
  var name: String
  var center: P
  var source: String
  var ceiling = "Missing"
  var ceilingCells = 0
  var members: [String] = []
}
struct Passage: Codable, Hashable {
  var from, to: String
  var opening: String?
  var times: [Double]
  var photos: [String]
}
struct Analysis: Codable, Hashable {
  var areas = [SurveyArea]()
  var passages = [Passage]()
  var drift = [RepeatCheck]()
  var weakParts = [String]()
  var mesh: MeshSummary?
  var cloudPoints = 0
  var ceilingMap = [P]()
  var quality = [SurfaceQuality]()
  var trackingGaps = 0
  var layout: LayoutFit?
  var crossings: [RouteCrossing]?
}
extension Room {
  func barrier(_ p: P, _ q: P, skipping: String? = nil) -> Part? {
    let ray = q - p
    for wall in parts where wall.kind == "wall" && wall.id != skipping {
      let den = dot(ray, wall.side)
      if abs(den) < 0.001 { continue }
      let t = dot(wall.center - p, wall.side) / den
      if t < 0.025 || t > 0.975 { continue }
      let hit = p + ray * t
      if !wall.inside(hit) { continue }
      if parts.contains(where: { part in
        part.aperture && part.inside(hit)
          && (part.parent == wall.id
            || (abs(dot(part.center - wall.center, wall.side)) < 0.1
              && abs(dot(part.axis, wall.axis)) > 0.97))
      }) {
        continue
      }
      return wall
    }
    return nil
  }
}

enum AreaFinder {
  static func distance(_ a: P, _ b: P) -> Float { length(flat(a - b)) }
  static func crossing(_ p: P, _ q: P, room: Room) -> Part? {
    for d in room.parts where d.kind == "door" || d.kind == "opening" {
      let u = dot(p - d.center, d.side)
      let v = dot(q - d.center, d.side)
      if u * v > 0 || abs(v - u) < 0.03 { continue }
      if d.inside(p + (q - p) * (u / (u - v))) { return d }
    }
    return nil
  }

  // Chapters partition photos. They never cut or duplicate measured floors.
  static func infer(_ s: inout Survey) {
    var zones = [SurveyArea]()
    for id in Set(s.shots.map(\.room)).sorted() {
      let room = s.rooms.first { $0.id == id }
      let indices = s.shots.indices.filter { s.shots[$0].room == id }
      var candidates = [SurveyArea]()
      func seed(_ p: P, _ name: String, _ source: String) {
        candidates.append(
          SurveyArea(id: id + "-A\(candidates.count+1)", name: name, center: p, source: source))
      }
      for sec in room?.sections ?? [] where sec.label != "unidentified" {
        seed(sec.center, sec.name, "RoomPlan")
      }
      // Additional centers come from repeated viewing targets rather than a timer.
      var targets = [P]()
      for k in indices {
        let shot = s.shots[k]
        let p = shot.position
        var focus = shot.subject ?? (p + shot.direction * 1.6)
        focus.z = p.z
        var aim = p + flat(focus - p) * 0.62
        if room?.barrier(p, aim) != nil { aim = p }
        targets.append(aim)
      }
      func cost(_ p: P, _ q: P) -> Float {
        var v = distance(p, q)
        if room?.barrier(p, q) != nil {
          v += 6
        } else if let room, crossing(p, q, room: room) != nil {
          v += 1.7
        }
        return v
      }
      for (j, t) in targets.enumerated() {
        if candidates.contains(where: { cost(t, $0.center) < 2.95 }) { continue }
        let nearby = targets[max(0, j - 3)..<min(j + 6, targets.count)].filter { cost(t, $0) < 1.8 }
        if nearby.count < 3 && !candidates.isEmpty { continue }
        let center = nearby.reduce(P.zero, +) / Float(max(1, nearby.count))
        if candidates.contains(where: { cost(center, $0.center) < 2.6 }) { continue }
        var name = "Area"
        if let parts = room?.parts {
          let close = parts.filter { cost(center, $0.center) < 2.5 }
          if close.contains(where: { $0.kind == "bathtub" || $0.kind == "toilet" }) {
            name = "Bathroom"
          } else if close.contains(where: { $0.kind == "stairs" }) {
            name = "Stairs"
          } else if close.contains(where: { $0.kind == "sofa" && $0.width > 1.5 }) {
            name = "Lounge"
          }
        }
        seed(center, name, "View cluster")
      }
      if candidates.isEmpty, let t = targets.first { seed(t, "Area", "View cluster") }
      var assignment = [Int]()
      for (j, t) in targets.enumerated() {
        let p = s.shots[indices[j]].position
        let costs = candidates.indices.map { k -> Float in
          let c = candidates[k].center
          let inertia = k == assignment.last ? Float(0.45) : 0
          return 0.72 * cost(t, c) + 0.28 * cost(p, c) - inertia
        }
        assignment.append(costs.indices.min(by: { costs[$0] < costs[$1] }) ?? 0)
      }
      // Reject one-frame switches, then drop empty seeds.
      if assignment.count > 2 {
        for j in 1..<(assignment.count - 1) where assignment[j - 1] == assignment[j + 1] {
          assignment[j] = assignment[j - 1]
        }
      }
      // A look through glass can produce a seed without a single camera on that side.
      // Fold those short excursions into the surrounding visit.
      for i in candidates.indices {
        let js = assignment.indices.filter { assignment[$0] == i }
        guard js.count <= 4, let first = js.first, let last = js.last, first > 0,
          last + 1 < assignment.count,
          assignment[first - 1] == assignment[last + 1], candidates[i].source != "RoomPlan"
        else { continue }
        for j in js { assignment[j] = assignment[first - 1] }
      }
      var folded = Set<Int>()
      for i in candidates.indices where !folded.contains(i) {
        let current = candidates[i]
        guard assignment.contains(i) else { continue }
        for k in candidates.indices where k > i && !folded.contains(k) && assignment.contains(k) {
          let other = candidates[k]
          let similar =
            (current.source != "RoomPlan" && other.source != "RoomPlan"
              && (current.name == other.name || current.name == "Area" || other.name == "Area"))
            || (current.name == "Living room" && other.name == "Lounge")
          let r = current.name == "Living room" ? Float(3.8) : Float(3.08)
          guard similar, cost(current.center, other.center) < r else { continue }
          folded.insert(k)
          if current.source != "RoomPlan" {
            candidates[i].center = (current.center + other.center) / 2
          }
          for j in assignment.indices where assignment[j] == k { assignment[j] = i }
        }
      }
      for k in candidates.indices {
        candidates[k].members = []
        let js = assignment.indices.filter { assignment[$0] == k }
        if candidates[k].source != "RoomPlan", !js.isEmpty {
          let center = js.reduce(P.zero) { $0 + targets[$1] } / Float(js.count)
          candidates[k].center = center
          let local = room?.parts.filter { cost(center, $0.center) < 3 } ?? []
          if local.contains(where: { $0.kind == "bathtub" || $0.kind == "toilet" }) {
            candidates[k].name = "Bathroom"
          } else if local.contains(where: { $0.kind == "table" })
            && local.contains(where: { $0.kind == "chair" })
            && !local.contains(where: { $0.kind == "sofa" && $0.width > 1.6 })
          {
            let seating =
              room?.parts.contains(where: {
                $0.kind == "sofa" && $0.width > 1.5 && cost(center, $0.center) < 4.3
              }) ?? false
            candidates[k].name = seating ? "Seating" : "Workspace"
          } else if local.filter({ $0.kind == "storage" }).count >= 2
            && !local.contains(where: { $0.kind == "sofa" || $0.kind == "stove" })
          {
            candidates[k].name = "Storage"
          }
        }
      }
      // A single large bathroom can have separate view clusters at the basin and shower.
      for i in candidates.indices where assignment.contains(i) && candidates[i].name == "Bathroom" {
        for k in candidates.indices
        where k > i && assignment.contains(k) && candidates[k].name == "Bathroom" {
          let p = candidates[i].center
          let q = candidates[k].center
          guard distance(p, q) < 3.95, room?.barrier(p, q) == nil,
            room.map({ crossing(p, q, room: $0) == nil }) ?? true
          else { continue }
          for j in assignment.indices where assignment[j] == k { assignment[j] = i }
          candidates[i].center = (p + q) / 2
        }
      }
      for (j, k) in indices.enumerated() { candidates[assignment[j]].members.append(s.shots[k].id) }
      var used = Set<Int>()
      for i in assignment where used.insert(i).inserted {
        var a = candidates[i]
        if a.name == "Area" { a.name = "Area \(zones.count+1)" }
        let n = zones.filter { $0.name == a.name || $0.name.hasPrefix(a.name + " ") }.count
        if n > 0 { a.name += " \(n+1)" }
        zones.append(a)
      }
    }
    s.analysis?.areas = zones
    rebuild(&s)
  }

  static func rebuild(_ s: inout Survey) {
    guard var a = s.analysis else { return }
    var lookup = [String: String]()
    var nearby = [String: Int]()
    for p in a.ceilingMap {
      if let z = a.areas.min(by: { distance($0.center, p) < distance($1.center, p) }),
        distance(z.center, p) < 4.5
      {
        nearby[z.id, default: 0] += 1
      }
    }
    for i in a.areas.indices {
      let group = a.areas[i]
      for id in group.members { lookup[id] = group.id }
      let count = nearby[group.id] ?? 0
      a.areas[i].ceilingCells = count
      a.areas[i].ceiling =
        count == 0 ? "Missing" : count >= max(15, group.members.count) ? "Good" : "Partial"
    }
    a.passages = []
    var last = 0
    for i in s.shots.indices {
      s.shots[i].areaID = lookup[s.shots[i].id]
      guard i > 0, let x = s.shots[i - 1].areaID, let y = s.shots[i].areaID, x != y else {
        continue
      }
      let shot = s.shots[i]
      let prev = s.shots[i - 1]
      var door: String?
      if let room = s.rooms.first(where: { $0.id == shot.room }) {
        for k in max(1, i - 2)...min(i + 2, s.shots.count - 1) {
          if let hit = crossing(s.shots[k - 1].position, s.shots[k].position, room: room) {
            door = hit.id
            break
          }
        }
      }
      if door == nil && i - last < 2 && i > 1 { continue }
      last = i
      if let k = a.passages.firstIndex(where: {
        Set([$0.from, $0.to]) == Set([x, y]) && $0.opening == door
      }) {
        a.passages[k].times.append(shot.time)
        a.passages[k].photos += [prev.id, shot.id]
      } else {
        a.passages.append(
          Passage(from: x, to: y, opening: door, times: [shot.time], photos: [prev.id, shot.id]))
      }
    }
    s.analysis = a
  }

  static func select(_ s: Survey) -> [Shot] {
    let pools = Dictionary(grouping: s.shots, by: { $0.areaID ?? $0.room })
    var ids = [String]()
    for p in s.shots {
      let key = p.areaID ?? p.room
      if !ids.contains(key) { ids.append(key) }
    }
    let budget = max(ids.count, min(36, max(6, 3 * ids.count)))
    var results = [Shot]()
    var used = Set<String>()

    let transitions = Set(s.analysis?.passages.filter { $0.opening != nil }.flatMap(\.photos) ?? [])
    func score(_ v: Shot, _ prior: [Shot]) -> Float {
      let gain = Set(v.surfaces).subtracting(used).count
      let coverage: Float = Float(min(6, gain)) * 0.29
      let quality: Float = v.score * 1.45 + (v.pixels[0] > 2000 ? 0.28 : 0) - (v.visualPenalty ?? 0)
      let context: Float = abs(v.direction.z) > 0.66 ? -1.6 : (v.surfaces.isEmpty ? -0.85 : 0)
      let inside =
        s.areas.first { $0.id == v.areaID }.map {
          min(distance($0.center, v.position) * 0.14, 0.75)
        } ?? 0
      let repeatView = prior.contains {
        dot($0.direction, v.direction) > 0.89 && distance($0.position, v.position) < 1.6
      }
      let diversity: Float = repeatView ? -4 : 0
      return coverage + quality + context + diversity - inside + (v.contextScore ?? 0)
        - (transitions.contains(v.id) ? 2.8 : 0)
    }
    for round in 0..<6 {
      for key in ids where results.count < budget {
        let prior = results.filter { ($0.areaID ?? $0.room) == key }
        let pool = (pools[key] ?? []).filter { v in !prior.contains { $0.id == v.id } }
        let ranked = pool.map { ($0, score($0, prior)) }
        guard let best = ranked.max(by: { $0.1 < $1.1 }), round == 0 || best.1 > 0 else { continue }
        results.append(best.0)
        used.formUnion(best.0.surfaces)
      }
    }
    return results.sorted { $0.time < $1.time }
  }
}
