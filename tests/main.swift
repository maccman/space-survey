import AVFoundation
import CoreVideo
import Foundation
import UIKit
import simd

func check(_ ok: Bool, _ message: String) {
  if !ok { fatalError(message) }
  print("PASS", message)
}
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
var model = Survey.example
let pt = P(4, 2, -9)
check(surveyPoint(pt) == P(4, 9, 2) && arPoint(surveyPoint(pt)) == pt, "Z-up basis and inverse")
let t = simd_float4x4(
  columns: (SIMD4(1, 0, 0, 0), SIMD4(0, 1, 0, 0), SIMD4(0, 0, 1, 0), SIMD4(1, 1.5, -2, 1)))
let probe = Shot(
  id: "P00001", room: "R1", file: "photos/P00001.jpg", time: 2.0, pose: cameraPose(t),
  intrinsics: [850, 850, 960, 540], pixels: [1920, 1080], score: 0.7)
check(
  probe.direction == P(0, 1, 0) && probe.position == P(1, 2, 1.5), "camera forward and translation")
check(abs(model.area - 48) < 0.0001 && model.rooms.count == 2, "two connected rooms and floor area")
let walls = model.rooms[0].walls
check(
  probe.sees(walls[2], among: walls) && !probe.sees(walls[0], among: walls),
  "forward photo visibility")
let eastWall = model.rooms[0].blocks.filter { $0.part.id == "R1-W2" }
let area = eastWall.reduce(Float(0)) { $0 + $1.size.x * $1.size.z }
check(abs(area - (15 - 1.2 * 2.2)) < 0.0001, "door cutout retained")
let polygon = [P(0, 0, 0), P(0, 4, 0), P(1, 4, 0), P(1, 1, 0), P(5, 1, 0), P(5, 0, 0)]
let indices = triangles(polygon)
var surface: Float = 0
for i in stride(from: 0, to: indices.count, by: 3) {
  surface += polygonArea(indices[i...i + 2].map { polygon[Int($0)] })
}
check(abs(surface - 8) < 0.001 && indices.count == 12, "concave clockwise floor")
let map = PlanMap(CGSize(width: 400, height: 400), model.bounds)
let door = model.rooms[0].parts.first { $0.kind == "door" }!
check(map.nearest(map.pt(door.center), model.rooms[0].parts)?.kind == "door", "touch a doorway")
try Files.fm.createDirectory(at: root, withIntermediateDirectories: true)
var skewed = model.rooms[0]
for i in skewed.parts.indices {
  skewed.parts[i].center = LayoutFit.rotate(skewed.parts[i].center, 0.31)
  skewed.parts[i].axis = LayoutFit.rotate(skewed.parts[i].axis, 0.31 + (i == 0 ? 0.019 : 0))
}
skewed.floors = skewed.floors.map { $0.map { LayoutFit.rotate($0, 0.31) } }
let fit = LayoutFit.solve([skewed])
let aligned = fit.rooms[0].walls
check(
  abs(dot(aligned[0].axis, aligned[1].axis)) < 0.0001 && fit.maxShift < 0.12
    && abs(fit.area - 30) < 0.3, "shared orthogonal fit preserves rotated floor")
var display = model
display.analysis = Analysis(layout: fit)
let rotated = PlanMap(CGSize(width: 400, height: 400), display)
check(
  length(flat(rotated.world(rotated.pt(door.center)) - door.center)) < 0.0001,
  "plan projection is invertible")
let small = try Export.prepare(model, full: false, root: root.appendingPathComponent("compact"))
let full = try Export.prepare(model, full: true, root: root.appendingPathComponent("full"))
check(small.count == 5 && full.count == 1, "sample exports")
model.sample = false
model.id = UUID().uuidString
model.status = "Recording"
let original = Files.dir(model)
defer { try? Files.fm.removeItem(at: original) }
try Files.save(model)
try Files.fm.createDirectory(
  at: original.appendingPathComponent("photos"), withIntermediateDirectories: true)
try Files.fm.createDirectory(
  at: original.appendingPathComponent("depth"), withIntermediateDirectories: true)
var item = probe
item.depth = "depth/P00001.f32"
item.depthPixels = [2, 2]
try Data(repeating: 0, count: 16).write(to: original.appendingPathComponent(item.depth!))
try Draw.plan(model).jpegData(compressionQuality: 0.92)!.write(
  to: original.appendingPathComponent(item.file))
model.shots = [item]
model.associate()
try Files.save(model)
let saved = Files.list().first { $0.id == model.id }!
check(
  saved.shots[0].surfaces.contains(walls[2].id)
    && saved.warnings.contains(where: { $0.contains("Interrupted") }),
  "recover interrupted survey and re-associate evidence")
let fake = root.appendingPathComponent("fixture")
let urls = try Export.prepare(saved, full: true, root: fake)
_ = try Export.prepare(saved, full: false, root: root.appendingPathComponent("chat"))
check(urls.count == 1, "full archive with synthetic photo and depth")

// Simulate a kill after image/depth finalization but before the survey metadata is updated.
try Recovery.checkpoint(item, in: original)
var interrupted = saved
interrupted.shots = []
Recovery.restore(&interrupted, at: original)
check(
  interrupted.shots.count == 1 && interrupted.shots[0].depth == item.depth,
  "recover journaled frame without the final index")
var orphan = item
orphan.id = "P00002"
orphan.file = "photos/P00002.jpg"
try Recovery.checkpoint(orphan, in: original)
Recovery.restore(&interrupted, at: original)
check(
  interrupted.shots.count == 1 && !interrupted.issues.isEmpty,
  "explain unfinished JPEG without exporting it")
let blind = Room(id: "blind", name: "Room", parts: [walls[1]], floors: [])
check(
  blind.barrier(P(5, 1.35, 1), P(7, 1.35, 1)) != nil
    && model.rooms[0].barrier(P(5, 1.35, 1), P(7, 1.35, 1)) == nil,
  "door aperture does not block a sight line")
let mesh = MeshJournal(original)
func syntheticAnchor(_ id: String, _ x: Float, _ t: Double) -> MeshChunk {
  let v: [Float] = [x, 0, 0, x + 0.5, 0, 0, x, 0.5, 0]
  let f: [UInt32] = [0, 1, 2]
  return MeshChunk(
    id: id, revision: t, vertices: v.withUnsafeBytes { Data($0) },
    faces: f.withUnsafeBytes { Data($0) }, transform: probe.pose)
}
try mesh.persist(syntheticAnchor("A", -2, 1))
try mesh.persist(syntheticAnchor("B", 6, 2))
try mesh.persist(syntheticAnchor("A", 0, 3))
try mesh.persist(syntheticAnchor("C", 0.01, 4))
let m = try MeshJournal(original).finish(saved)
let ranges = try JSONDecoder().decode(
  [AnchorRecord].self, from: Data(contentsOf: original.appendingPathComponent("mesh_anchors.json")))
check(
  ranges.map(\.vertexOffset) == [0, 3, 6] && ranges.map(\.faceOffset) == [0, 1, 2],
  "preserve neighboring tile faces and offsets")
check(
  m.anchors == 3 && m.revisions == 4 && m.minimum.x == 0 && m.maximum.x == 6.5 && m.faces == 3,
  "latest version of all mesh tiles survives reload")
let indexedMesh = root.appendingPathComponent("indexed-mesh")
try Files.fm.createDirectory(at: indexedMesh, withIntermediateDirectories: true)
for name in ["mesh.ply", "mesh_anchors.json"] {
  try Files.fm.copyItem(
    at: original.appendingPathComponent(name), to: indexedMesh.appendingPathComponent(name))
}
let cloud = try CloudWriter(original)
cloud.append(P(0, 2, 1), nil, 0)
cloud.append(P(0, 2, 1), nil, 0)
cloud.append(P(1, 2, 1), nil, 0)
let total = try cloud.finish()
check(total == 2, "voxel depth fallback")
let ply = try Data(contentsOf: original.appendingPathComponent("depth-cloud.ply"))
check(
  ply.count - ply.range(of: Data("end_header\n".utf8))!.upperBound == 30,
  "binary PLY header and point stride")
var grouped = saved
grouped.shots = (0..<12).map { i in
  var shot = probe
  shot.id = "T\(i)"
  shot.time = Double(i)
  shot.pose[12] = i < 4 || i > 8 ? 1 : 8
  shot.room = "R1"
  return shot
}
grouped.rooms[0].sections = [
  SurveySection(label: "kitchen", center: P(1, 3, 1)),
  SurveySection(label: "livingRoom", center: P(8, 3, 1)),
]
grouped.analysis = Analysis()
AreaFinder.infer(&grouped)
check(
  grouped.areas.count == 2 && grouped.shots[0].areaID == grouped.shots[11].areaID,
  "revisits reuse area")
check(Set(grouped.curated.compactMap(\.areaID)).count == 2, "each area has a curated view")
let before = grouped.areas[0].id
grouped.splitArea(before, before: grouped.areas[0].members[1])
check(
  grouped.areas.count == 3 && grouped.shots[0].areaID != grouped.shots[1].areaID, "manual split")
grouped.joinArea(grouped.areas[1].id, into: before)
check(
  grouped.areas.count == 2 && grouped.shots[0].areaID == grouped.shots[1].areaID, "manual merge")
let inspector = SurveyEngine(original)
var cells = [Cell: Bucket]()
for k in 0..<24 {
  var b = Bucket()
  for _ in 0..<5 { b.add(0) }
  cells[Cell(P(Float(k), 1, 0))] = b
}
inspector.compare(cells, feature: "floor", shot: probe)
for key in cells.keys {
  var b = Bucket()
  for _ in 0..<5 { b.add(0.117) }
  cells[key] = b
}
var revisit = probe
revisit.time = 60
revisit.id = "P00006"
inspector.compare(cells, feature: "floor", shot: revisit)
check(inspector.drift.first?.flagged == true, "detect a repeated floor displaced by 11.7 cm")
let permission = Approval(masks: [item.id: [CGRect(x: 0, y: 0, width: 1, height: 1)]])
let reviewed = try Export.prepare(
  saved, full: true, root: root.appendingPathComponent("reviewed"), approval: permission)
let excluded = try Export.prepare(
  saved, full: true, root: root.appendingPathComponent("excluded"), approval: Approval())
check(reviewed.count == 1 && excluded.count == 1, "reviewed copy with and without approved media")
let masked = PhotoAnalysis.rgb(
  root.appendingPathComponent("reviewed/attachments/P00001.jpg"), 48, 48)!
check(
  stride(from: 0, to: masked.count, by: 4).allSatisfy { masked[$0] < 5 },
  "photo mask rendered before encoding")
let sheet = PhotoAnalysis.rgb(
  root.appendingPathComponent("reviewed/attachments/contact-1.jpg"), 1536, 660)!
check(sheet[(306 * 1536 + 256) * 4] < 5, "contact sheet uses masked JPEG")
let videoDir = root.appendingPathComponent("movie")
try Files.fm.createDirectory(at: videoDir, withIntermediateDirectories: true)
let maker = Walkthrough(videoDir) { message in print("AVAssetWriter:", message) }
let clock = DispatchSemaphore(value: 0)
for i in 0..<36 {
  var raw: CVPixelBuffer?
  precondition(
    CVPixelBufferCreate(
      nil, 640, 480, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
      [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &raw) == kCVReturnSuccess)
  let buffer = raw!
  CVPixelBufferLockBaseAddress(buffer, [])
  for plane in 0..<2 {
    memset(
      CVPixelBufferGetBaseAddressOfPlane(buffer, plane)!, plane == 0 ? Int32(i * 4 + 32) : 128,
      CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
        * CVPixelBufferGetHeightOfPlane(buffer, plane))
  }
  CVPixelBufferUnlockBaseAddress(buffer, [])
  let data = try JSONSerialization.data(withJSONObject: [
    "time": Double(i) / 30, "pose": probe.pose, "intrinsics": [500, 500, 320, 240],
    "pixels": [640, 480], "room": "R1", "tracking": true,
  ])
  let meta = try JSONDecoder().decode(FrameInfo.self, from: data)
  maker.append(buffer, meta)
  Thread.sleep(forTimeInterval: 1 / 30)
}
Task.detached {
  await maker.finish()
  do {
    let rows = RecordedFrame.read(videoDir)
    var source = probe
    source.time = rows[2].frame.time
    source.pixels = [640, 480]
    source.intrinsics = rows[2].frame.intrinsics
    var backed = Survey(name: "Frame test", rooms: model.rooms, shots: [source])
    VideoFrames.consolidate(&backed, base: videoDir, frames: Array(rows.dropLast()))
    check(backed.shots[0].videoFrame == nil, "keep JPEG when movie and log disagree")
    VideoFrames.consolidate(&backed, base: videoDir, frames: rows)
    check(
      backed.shots[0].videoFrame?.logIndex == 2
        && VideoFrames.image(backed.shots[0], at: videoDir, size: 320) != nil,
      "load a verified view from the movie")
    let movieView = backed.shots[0]
    let decodedCount = await withTaskGroup(of: Bool.self) { group in
      for i in 0..<30 {
        var view = movieView
        view.id = "Batch-\(i)"
        let target = view
        group.addTask { await VideoFrames.load(target, at: videoDir, size: 160) != nil }
      }
      var count = 0
      for await success in group where success { count += 1 }
      return count
    }
    check(decodedCount == 30, "concurrent thumbnail requests complete without stalling the gallery")
    var route = [RecordedFrame]()
    for j in 0...60 {
      var f = rows[0].frame
      f.time = Double(j) * 0.15
      f.pose[12] = j < 30 ? 5 + Float(j) / 15 : 7 - Float(j - 30) / 15
      f.pose[13] = 3.5
      route.append(RecordedFrame(index: j, frame: f))
    }
    var isolated = backed
    isolated.rooms = [model.rooms[0]]
    let links = RouteAnalysis.crossings(isolated, frames: route)
    check(
      links.count == 1 && links[0].confirmed == nil, "repeated unmodeled crossing is a hypothesis")
    isolated.analysis = Analysis(layout: LayoutFit.solve(isolated.rooms), crossings: links)
    isolated.analysis?.crossings?[0].confirmed = true
    check(
      isolated.fitted.parts.count == isolated.parts.count + 1,
      "only the fitted copy receives a confirmed opening")
    let maskedURL = videoDir.appendingPathComponent("reviewed.mov")
    try await ReviewedVideo.write(
      videoDir.appendingPathComponent("walkthrough.mov"), to: maskedURL, ranges: [0.35...0.79])
    let edited = AVURLAsset(url: maskedURL)
    let tracks = try await edited.loadTracks(withMediaType: .video)
    let checkReader = try AVAssetReader(asset: edited)
    let decoded = AVAssetReaderTrackOutput(
      track: tracks[0],
      outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
    checkReader.add(decoded)
    checkReader.startReading()
    var visible = 0
    var black = 0
    while let b = decoded.copyNextSampleBuffer(), let image = b.imageBuffer {
      CVPixelBufferLockBaseAddress(image, .readOnly)
      let pixel = CVPixelBufferGetBaseAddress(image)!.load(as: UInt8.self)
      CVPixelBufferUnlockBaseAddress(image, .readOnly)
      if (0.35...0.79).contains(b.presentationTimeStamp.seconds) {
        if pixel > 18 { visible += 1 }
      } else {
        precondition(pixel < 9)
        black += 1
      }
    }
    check(
      visible > 4 && black > 4, "unapproved video frames are black and reviewed interval is visible"
    )
    let asset = AVURLAsset(url: videoDir.appendingPathComponent("walkthrough.mov"))
    let video = try await asset.loadTracks(withMediaType: .video)
    let audio = try await asset.loadTracks(withMediaType: .audio)
    check(video.count == 1 && audio.isEmpty, "silent video track")
    let descriptions = try await video[0].load(.formatDescriptions)
    check(descriptions.first?.mediaSubType.rawValue == kCMVideoCodecType_HEVC, "HEVC encoding")
    let reader = try AVAssetReader(asset: asset)
    let stream = AVAssetReaderTrackOutput(track: video[0], outputSettings: nil)
    reader.add(stream)
    reader.startReading()
    var timestamps = [Double]()
    while let frame = stream.copyNextSampleBuffer() {
      if frame.numSamples > 0 && frame.totalSampleSize > 0 {
        timestamps.append(frame.presentationTimeStamp.seconds)
      }
    }
    let lines = try String(
      contentsOf: videoDir.appendingPathComponent("video_frames.jsonl"), encoding: .utf8
    ).split(separator: "\n")
    let recorded = try lines.map {
      try JSONDecoder().decode(FrameInfo.self, from: Data($0.utf8)).time
    }
    check(
      recorded.count > 15 && recorded.count == timestamps.count
        && zip(recorded, timestamps.sorted()).allSatisfy { abs($0 - $1) < 0.002 },
      "encoded frame times match pose log within 2 ms")
  } catch { fatalError(error.localizedDescription) }
  clock.signal()
}
check(clock.wait(timeout: .now() + 25) == .success, "video finalization")
