import ARKit
import Foundation
import simd

private func commit(_ staging: URL, _ dest: URL) throws {
  if Files.fm.fileExists(atPath: dest.path) {
    _ = try Files.fm.replaceItemAt(dest, withItemAt: staging)
  } else {
    try Files.fm.moveItem(at: staging, to: dest)
  }
}
extension Data {
  fileprivate mutating func store<T>(_ value: T) {
    var value = value
    Swift.withUnsafeBytes(of: &value) { append(contentsOf: $0) }
  }
}
// Stream a color cloud from calibrated keyframes even when ARKit provides no mesh.
final class CloudWriter {
  let url, stage: URL
  let handle: FileHandle
  var buf = Data()
  var seen = Set<UInt64>()
  var count = 0
  var failed = false
  static func header(_ n: Int) -> Data {
    Data(
      ("ply\nformat binary_little_endian 1.0\ncomment Space Survey sceneDepth meters Z up\ncomment "
        + String(repeating: " ", count: max(1, 18 - String(n).count))
        + "\nelement vertex \(n)\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nend_header\n")
        .utf8)
  }
  init(_ base: URL) throws {
    url = base.appendingPathComponent("depth-cloud.ply")
    stage = base.appendingPathComponent(".cloud-staging")
    let header = Self.header(0)
    try header.write(to: stage)
    handle = try FileHandle(forWritingTo: stage)
    try handle.seekToEnd()
  }
  func append(_ p: P, _ rgb: [UInt8]?, _ i: Int) {
    guard !failed else { return }
    // Bound memory on long walks. Distant revisits may contribute a second observation.
    if seen.count >= 450_000 { seen.removeAll(keepingCapacity: true) }
    func q(_ v: Float) -> UInt64 { UInt64(truncatingIfNeeded: Int(floor(v / 0.03))) & 0x1fffff }
    let key = q(p.x) | q(p.y) << 21 | q(p.z) << 42
    guard seen.insert(key).inserted else { return }
    buf.store(p.x)
    buf.store(p.y)
    buf.store(p.z)
    for c in 0..<3 { buf.append(rgb?[i * 4 + c] ?? 170) }
    count += 1
    if buf.count > 131072 {
      do {
        try handle.write(contentsOf: buf)
        buf.removeAll(keepingCapacity: true)
      } catch { failed = true }
    }
  }
  func finish() throws -> Int {
    if failed { throw MediaError("Cloud write failed.") }
    try handle.write(contentsOf: buf)
    try handle.seek(toOffset: 0)
    try handle.write(contentsOf: Self.header(count))
    try handle.close()
    if count > 0 { try commit(stage, url) } else { try? Files.fm.removeItem(at: stage) }
    return count
  }
}

struct MeshSummary: Codable, Hashable {
  var anchors: Int
  var revisions: Int
  var vertices: Int
  var faces: Int
  var minimum: P
  var maximum: P
  var missingAreas: [String]
  var routeFraction: Float
  var partial: Bool { faces == 0 || !missingAreas.isEmpty || routeFraction < 0.75 }
}
struct MeshChunk {
  var id: String
  var revision: Double
  var vertices: Data
  var faces: Data
  var transform: [Float]
  var nv: Int { vertices.count / 12 }
  var nf: Int { faces.count / 12 }
  init(_ anchor: ARMeshAnchor, _ time: Double) {
    id = anchor.identifier.uuidString
    revision = time
    let t = anchor.transform
    let g = anchor.geometry
    let v = g.vertices
    let f = g.faces
    transform = cameraPose(t)
    vertices = Data(capacity: v.count * 12)
    faces = Data(capacity: f.count * 12)
    let base = v.buffer.contents().advanced(by: v.offset)
    for i in 0..<v.count {
      let raw = base.advanced(by: i * v.stride)
      let q = surveyPoint(
        xyz(
          t
            * SIMD4<Float>(
              raw.load(as: Float.self), raw.load(fromByteOffset: 4, as: Float.self),
              raw.load(fromByteOffset: 8, as: Float.self), 1)))
      vertices.store(q.x)
      vertices.store(q.y)
      vertices.store(q.z)
    }
    let ptr = f.buffer.contents()
    for j in 0..<(f.count * 3) {
      let value =
        f.bytesPerIndex == 2
        ? UInt32(ptr.load(fromByteOffset: 2 * j, as: UInt16.self))
        : ptr.load(fromByteOffset: 4 * j, as: UInt32.self)
      faces.store(value)
    }
  }
  init(id: String, revision: Double, vertices: Data, faces: Data, transform: [Float]) {
    self.id = id
    self.revision = revision
    self.vertices = vertices
    self.faces = faces
    self.transform = transform
  }
}
struct AnchorRecord: Codable {
  var id: String
  var lastUpdate: Double
  var transform: [Float]
  var vertices: Int
  var faces: Int
  var revisionCount: Int
}

// RoomPlan owns the AR session delegate. Sample current anchors on a bounded serial queue.
// ARKit may evict distant tiles, so absence from a later frame does not erase a tile.
final class MeshJournal: @unchecked Sendable {
  let base: URL
  let queue = DispatchQueue(label: "survey.mesh", qos: .utility)
  let gate = DispatchSemaphore(value: 1)
  var signatures = [String: Int]()
  var error: String?
  var last: Double = -99
  init(_ folder: URL) { base = folder }
  var folder: URL { base.appendingPathComponent(".anchors") }
  func sample(_ frame: ARFrame, time: Double, force: Bool = false) {
    guard force || time - last > 0.85 else { return }
    guard force || gate.wait(timeout: .now()) == .success else { return }
    last = time
    let anchors = frame.anchors.compactMap { $0 as? ARMeshAnchor }
    // Retain immutable anchor snapshots, never the ARFrame or camera pool.
    queue.async { [self] in
      defer { if !force { gate.signal() } }
      for anchor in anchors {
        let key = anchor.identifier.uuidString
        let g = anchor.geometry
        guard g.vertices.count > 0 && g.faces.count > 0 else { continue }
        var h = Hasher()
        h.combine(g.faces.count)
        h.combine(g.vertices.count)
        for i in 0..<4 { h.combine(anchor.transform[i]) }
        for i in stride(from: 0, to: g.vertices.count, by: max(1, g.vertices.count / 12)) {
          h.combine(
            g.vertices.buffer.contents().load(
              fromByteOffset: g.vertices.offset + i * g.vertices.stride, as: Float.self))
        }
        let hash = h.finalize()
        if !force && signatures[key] == hash { continue }
        do {
          try persist(MeshChunk(anchor, time))
          signatures[key] = hash
        } catch {
          self.error = error.localizedDescription
          break
        }
      }
    }
  }
  func persist(_ c: MeshChunk) throws {
    try Files.fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent(c.id)
    let previous = (try? read(file).0.revisionCount) ?? 0
    let record = AnchorRecord(
      id: c.id, lastUpdate: c.revision, transform: c.transform, vertices: c.nv, faces: c.nf,
      revisionCount: previous + 1)
    let meta = try Files.json(record, pretty: false)
    var body = Data()
    body.store(UInt32(meta.count))
    body.append(meta)
    body.append(c.vertices)
    body.append(c.faces)
    try body.write(to: file, options: .atomic)
  }
  func read(_ file: URL) throws -> (AnchorRecord, Data, Data) {
    let data = try Data(contentsOf: file, options: .mappedIfSafe)
    guard data.count >= 4 else { throw MediaError("Short mesh record") }
    let n = Int(data.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
    guard data.count >= n + 4 else { throw MediaError("Short mesh record") }
    let r = try JSONDecoder().decode(AnchorRecord.self, from: data.subdata(in: 4..<4 + n))
    let offset = 4 + n + r.vertices * 12
    guard data.count == offset + r.faces * 12 else { throw MediaError("Invalid mesh buffer") }
    return (r, data.subdata(in: 4 + n..<offset), data.subdata(in: offset..<data.count))
  }
  func finish(_ s: Survey) throws -> MeshSummary {
    queue.sync {}
    let files =
      (try? Files.fm.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    var items = try files.map { try (read($0).0, $0) }
    items.sort { $0.0.lastUpdate > $1.0.lastUpdate }
    var summary = MeshSummary(
      anchors: items.count, revisions: items.reduce(0) { $0 + $1.0.revisionCount }, vertices: 0,
      faces: 0, minimum: .zero, maximum: .zero, missingAreas: [], routeFraction: 0)
    guard !items.isEmpty else { return summary }
    let stage = base.appendingPathComponent(".mesh-staging")
    func header() -> Data {
      var h =
        "ply\nformat binary_little_endian 1.0\ncomment Space Survey cumulative anchors meters Z up\n"
      h +=
        "comment "
        + String(
          repeating: " ", count: 36 - String(summary.vertices).count - String(summary.faces).count)
      h +=
        "\nelement vertex \(summary.vertices)\nproperty float x\nproperty float y\nproperty float z\nelement face \(summary.faces)\nproperty list uchar int vertex_indices\nend_header\n"
      return Data(h.utf8)
    }
    try header().write(to: stage)
    let out = try FileHandle(forWritingTo: stage)
    try out.seekToEnd()
    var footprint = Set<Cell>()
    for (_, file) in items {
      let (r, vertices, _) = try read(file)
      try out.write(contentsOf: vertices)
      vertices.withUnsafeBytes { raw in
        let v = raw.bindMemory(to: Float.self)
        for j in 0..<r.vertices {
          let p = P(v[3 * j], v[3 * j + 1], v[3 * j + 2])
          if j == 0 && summary.vertices == 0 {
            summary.minimum = p
            summary.maximum = p
          }
          summary.minimum = simd_min(p, summary.minimum)
          summary.maximum = simd_max(p, summary.maximum)
          footprint.insert(Cell(p, 0.65))
        }
      }
      summary.vertices += r.vertices
    }
    var offset: UInt32 = 0
    var occupied = Set<SIMD3<Int32>>()
    // Newer triangles take precedence on overlapping, reissued ARKit tiles.
    for (_, file) in items {
      let (r, v, f) = try read(file)
      var faces = Data()
      var current = Set<SIMD3<Int32>>()
      v.withUnsafeBytes { raw in
        let xyz = raw.bindMemory(to: Float.self)
        f.withUnsafeBytes { buf in
          let ids = buf.bindMemory(to: UInt32.self)
          for i in 0..<r.faces {
            var center = P.zero
            var valid = true
            for j in 0..<3 {
              let k = Int(ids[3 * i + j])
              if k >= r.vertices {
                valid = false
                break
              }
              center += P(xyz[3 * k], xyz[3 * k + 1], xyz[3 * k + 2])
            }
            guard valid else { continue }
            let key = SIMD3<Int32>((center / 0.15).rounded(.down))
            if occupied.contains(key) { continue }
            current.insert(key)
            faces.append(3)
            for j in 0..<3 { faces.store(offset + ids[i * 3 + j]) }
            summary.faces += 1
          }
        }
      }
      occupied.formUnion(current)
      offset += UInt32(r.vertices)
      try out.write(contentsOf: faces)
    }
    try out.seek(toOffset: 0)
    try out.write(contentsOf: header())
    try out.close()
    try commit(stage, base.appendingPathComponent("mesh.ply"))
    try Files.json(items.map { $0.0 }, pretty: false).write(
      to: base.appendingPathComponent("mesh_anchors.json"), options: .atomic)
    func nearby(_ p: P) -> Bool {
      let k = Cell(p, 0.65)
      for i in -1...1 {
        for j in -1...1 {
          var n = k
          n.x += i
          n.y += j
          if footprint.contains(n) { return true }
        }
      }
      return false
    }
    summary.missingAreas = s.areas.filter { !nearby($0.center) }.map(\.id)
    summary.routeFraction =
      Float(s.shots.filter { nearby($0.position) }.count) / Float(max(1, s.shots.count))
    return summary
  }
}
