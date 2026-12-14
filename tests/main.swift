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
