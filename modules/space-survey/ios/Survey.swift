import Foundation
import simd

typealias P = SIMD3<Float>

func surveyPoint(_ v: P) -> P { P(v.x, -v.z, v.y) }
func arPoint(_ v: P) -> P { P(v.x, v.z, -v.y) }
func xyz(_ v: SIMD4<Float>) -> P { P(v.x, v.y, v.z) }
func flat(_ v: P) -> P { P(v.x, v.y, 0) }
func metres(_ value: Float) -> String { String(format: "%.2f m", value) }
func cameraPose(_ t: simd_float4x4) -> [Float] {
  (0..<4).flatMap { i -> [Float] in
    let v = surveyPoint(xyz(t[i]))
    return [v.x, v.y, v.z, t[i].w]
  }
}
func polygonArea(_ ring: [P]) -> Float {
  guard ring.count >= 3 else { return 0 }
  var result: Float = 0
  for i in ring.indices { result += simd_cross(ring[i], ring[(i + 1) % ring.count]).z }
  return result / 2
}

struct Bounds {
  var low: P
  var high: P
  init(_ pts: [P]) {
    low = pts.first ?? P(-1, -1, 0)
    high = pts.first ?? P(1, 1, 2)
    for p in pts.dropFirst() {
      low = simd_min(low, p)
      high = simd_max(high, p)
    }
  }
  var center: P { (low + high) * 0.5 }
  var size: P { high - low }
}

struct Part: Codable, Identifiable, Hashable {
  var id: String
  var kind: String
  var center: P
  var width: Float
  var depth: Float
  var height: Float
  var axis: P
  var confidence: String = "high"
  var parent: String?
  var corners: [P] = []
  var approxCurve: Bool = false
  var start: P { center - axis * width / 2 }
  var end: P { center + axis * width / 2 }
  var side: P { P(-axis.y, axis.x, 0) }
  var bottom: Float { center.z - height / 2 }
  var top: Float { center.z + height / 2 }
  var aperture: Bool { ["door", "window", "opening"].contains(kind) }
  var label: String { kind.capitalized }
  func inside(_ p: P) -> Bool {
    abs(simd_dot(p - center, axis)) <= width / 2 + 0.05 && abs(p.z - center.z) <= height / 2 + 0.05
  }
}

struct Room: Codable, Identifiable, Hashable {
  var id: String
  var name: String
  var parts: [Part]
  var floors: [[P]]
  var sections: [SurveySection]?
  var area: Float { floors.reduce(0) { $0 + abs(polygonArea($1)) } }
  var walls: [Part] { parts.filter { $0.kind == "wall" } }
  var bounds: Bounds {
    Bounds(
      floors.flatMap { $0 }
        + parts.flatMap { [$0.start, $0.end, $0.center + P(0, 0, $0.height / 2)] })
  }
}

struct Shot: Codable, Identifiable, Hashable {
  var id: String
  var room: String
  var file: String
  var time: Double
  var pose: [Float]
  var intrinsics: [Float]
  var pixels: [Int]
  var score: Float
  var orientation: String = "right"
  var depth: String?
  var confidenceMap: String?
  var depthPixels: [Int]?
  var surfaces: [String] = []
  var areaID: String?
  var evidence: [Evidence]?
  var ceilingCells: Int?
  var visualPenalty: Float?
  var contextScore: Float?
  var subject: P?
  var videoFrame: FrameReference?
  var position: P { P(pose[12], pose[13], pose[14]) }
  var direction: P { -P(pose[8], pose[9], pose[10]) }

  // Conservative view-frustum match. Surfaces behind a closer wall are excluded.
  func sees(_ part: Part, among walls: [Part]) -> Bool {
    let horizontal = P(pose[0], pose[1], pose[2])
    let vertical = P(pose[4], pose[5], pose[6])
    for point in [
      part.center, part.center + part.axis * (0.35 * part.width),
      part.center - part.axis * (0.35 * part.width),
    ] {
      let ray = point - position
      let distance = simd_dot(ray, direction)
      guard distance > 0.15 else { continue }
      let x = intrinsics[0] * simd_dot(ray, horizontal) / distance + intrinsics[2]
      let y = -intrinsics[1] * simd_dot(ray, vertical) / distance + intrinsics[3]
      guard x >= 0, y >= 0, x < Float(pixels[0]), y < Float(pixels[1]) else { continue }
      let blocked = walls.contains { w in
        if w.id == part.id || w.id == part.parent { return false }
        let d = simd_dot(ray, w.side)
        if abs(d) < 0.0001 { return false }
        let f = simd_dot(w.center - position, w.side) / d
        return f > 0.01 && f < 0.97 && w.inside(position + ray * f)
      }
      if !blocked { return true }
    }
    return false
  }
}

struct Survey: Codable, Identifiable, Hashable {
  var id = UUID().uuidString
  var name: String
  var date = Date()
  var rooms: [Room] = []
  var shots: [Shot] = []
  var issues: [String] = []
  var status = "Recording"
  var sample = false
  var analysis: Analysis?
  var selection: [String]?
  var areas: [SurveyArea] { analysis?.areas ?? [] }
  var recommended: [Shot] { AreaFinder.select(self) }
  var area: Float { rooms.reduce(0) { $0 + $1.area } }
  var bounds: Bounds { Bounds(rooms.flatMap { [$0.bounds.low, $0.bounds.high] }) }
  var parts: [Part] { rooms.flatMap(\.parts) }
  var coverage: Set<String> { Set(shots.flatMap(\.surfaces)) }
  var warnings: [String] {
    if sample { return ["Illustrative geometry only. No camera or LiDAR data was collected."] }
    var items = issues
    if status == "Recording" {
      items.append("Interrupted scan. Check the saved rooms and media before use.")
    }
    for r in rooms {
      if analysis == nil {
        let seen = Set(shots.filter { $0.room == r.id }.flatMap(\.surfaces))
        let count = r.parts.filter { ($0.aperture || $0.kind == "wall") && !seen.contains($0.id) }
          .count
        if count > 0 { items.append("\(r.name) · \(count) walls or openings lack a photo.") }
      }
      if r.area == 0 { items.append("\(r.name) · Incomplete floor outline.") }
      let uncertain = r.parts.filter { $0.confidence == "low" }
      if uncertain.contains(where: { $0.aperture || $0.kind == "wall" }) {
        items.append("\(r.name) · Check uncertain walls or openings.")
      }
      let objects = uncertain.filter { !$0.aperture && $0.kind != "wall" }
      if !objects.isEmpty {
        items.append("\(r.name) · \(objects.count) object detections are uncertain.")
      }
      if r.parts.contains(where: { $0.approxCurve }) {
        items.append("\(r.name) · Curved wall approximated in preview. Refer to RoomPlan geometry.")
      }
    }
    if let a = analysis {
      if !a.weakParts.isEmpty {
        items.append("\(a.weakParts.count) walls or openings need better views.")
      }
      for zone in a.areas where zone.ceiling != "Good" {
        items.append("\(zone.name) · \(zone.ceiling) ceiling coverage.")
      }
      for link in a.crossings ?? [] where link.confirmed == nil {
        items.append(
          "Possible doorway at \(Int(link.times[0]))s. Check the two passes in Scan notes.")
      }
      for drift in a.drift where drift.flagged { items.append(drift.message) }
      if let m = a.mesh, m.partial {
        items.append("Partial mesh. Check the depth cloud and original maps.")
      }
    }
    return items
  }
  mutating func associate() {
    for i in shots.indices {
      guard let room = rooms.first(where: { $0.id == shots[i].room }) else { continue }
      let walls = room.walls
      let shot = shots[i]
      shots[i].surfaces = room.parts.filter { shot.sees($0, among: walls) }.map(\.id)
    }
  }
  var curated: [Shot] {
    if let selection {
      let index = Dictionary(shots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
      return selection.compactMap { index[$0] }
    }
    return recommended
  }
}

enum Files {
  static let fm = FileManager.default
  static var base: URL {
    fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
      "Spaces", isDirectory: true)
  }
  static func dir(_ s: Survey) -> URL { base.appendingPathComponent(s.id, isDirectory: true) }
  static func json<T: Encodable>(_ item: T, pretty: Bool = true) throws -> Data {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .iso8601
    if pretty { e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] }
    return try e.encode(item)
  }
  static func save(_ s: Survey) throws {
    var url = dir(s)
    try fm.createDirectory(at: url, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
    try json(s, pretty: false).write(
      to: url.appendingPathComponent("survey.json"), options: .atomic)
  }
  static func list() -> [Survey] {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let dirs = (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []
    return dirs.compactMap { p -> Survey? in
      guard let d = try? Data(contentsOf: p.appendingPathComponent("survey.json")),
        var s = try? decoder.decode(Survey.self, from: d)
      else { return nil }
      if s.status == "Recording" { Recovery.restore(&s, at: p) }
      return s
    }.sorted { $0.date > $1.date }
  }
  static func available(_ url: URL) -> Int64 {
    (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
      .volumeAvailableCapacityForImportantUsage) ?? Int64.max
  }
}

// Sample data never enters a captured survey.
extension Survey {
  static var example: Survey {
    func room(_ index: Int, _ name: String, _ x: Float, _ y: Float, _ w: Float, _ d: Float) -> Room
    {
      let p = [P(x, y, 0), P(x + w, y, 0), P(x + w, y + d, 0), P(x, y + d, 0)]
      var r = Room(id: "R\(index)", name: name, parts: [], floors: [p])
      for i in p.indices {
        let a = p[i]
        let b = p[(i + 1) % 4]
        r.parts.append(
          Part(
            id: "R\(index)-W\(i+1)", kind: "wall", center: (a + b) / 2 + P(0, 0, 1.5),
            width: simd_distance(a, b), depth: 0, height: 3, axis: simd_normalize(b - a)))
      }
      return r
    }
    var studio = room(1, "Studio", 0, 0, 6, 5)
    var study = room(2, "Study", 6, 0, 3.6, 5)
    func opening(_ r: inout Room, _ wall: Int, _ x: Float, _ y: Float, _ w: Float, _ window: Bool) {
      let part = r.walls[wall]
      r.parts.append(
        Part(
          id: "\(r.id)-O\(r.parts.count)", kind: window ? "window" : "door",
          center: P(x, y, window ? 1.65 : 1.1), width: w, depth: 0, height: window ? 1.9 : 2.2,
          axis: part.axis, parent: part.id))
    }
    opening(&studio, 1, 6, 1.35, 1.2, false)
    opening(&study, 3, 6, 1.35, 1.2, false)
    opening(&studio, 0, 1.25, 0, 1, false)
    opening(&studio, 2, 3, 5, 3.7, true)
    opening(&study, 2, 7.8, 5, 2.2, true)
    opening(&studio, 3, 0, 2.8, 2.1, true)
    func object(
      _ r: inout Room, _ name: String, _ x: Float, _ y: Float, _ width: Float, _ depth: Float,
      _ h: Float
    ) {
      r.parts.append(
        Part(
          id: "\(r.id)-F\(r.parts.count)", kind: name, center: P(x, y, h / 2), width: width,
          depth: depth, height: h, axis: P(1, 0, 0)))
    }
    object(&studio, "sofa", 2.7, 3.9, 3.15, 0.98, 0.86)
    object(&studio, "table", 2.7, 2.45, 1.75, 0.9, 0.43)
    object(&studio, "chair", 4.85, 2.68, 0.88, 0.87, 0.82)
    object(&study, "table", 7.84, 3.87, 2.3, 0.95, 0.76)
    object(&study, "chair", 7.78, 2.93, 0.69, 0.6, 0.89)
    object(&study, "storage", 8.7, 1.5, 0.76, 1.85, 1.38)
    return Survey(
      id: "sample", name: "Studio & study", rooms: [studio, study], status: "Sample", sample: true)
  }
}
