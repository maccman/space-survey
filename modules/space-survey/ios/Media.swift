import ARKit
import AVFoundation
import CoreImage
import Metal
import UIKit
import simd

struct FrameInfo: Codable {
  var time: Double
  var room: String
  var pose: [Float]
  var intrinsics: [Float]
  var pixels: [Int]
  var tracking: Bool
  init(_ f: ARFrame, _ room: String, _ origin: Double) {
    self.room = room
    time = f.timestamp - origin
    pose = cameraPose(f.camera.transform)
    let k = f.camera.intrinsics
    intrinsics = [k[0, 0], k[1, 1], k[2, 0], k[2, 1]]
    pixels = [CVPixelBufferGetWidth(f.capturedImage), CVPixelBufferGetHeight(f.capturedImage)]
    if case .normal = f.camera.trackingState { tracking = true } else { tracking = false }
  }
}

struct MediaError: LocalizedError {
  var errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

final class Walkthrough: @unchecked Sendable {
  let queue = DispatchQueue(label: "survey.movie", qos: .userInitiated)
  private let gate = DispatchSemaphore(value: 2)
  private var writer: AVAssetWriter?
  private var input: AVAssetWriterInput?
  private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
  private var log: FileHandle?
  private var failed = false
  private var previous: Double = -1
  private let folder: URL
  private let report: (String) -> Void
  init(_ folder: URL, report: @escaping (String) -> Void) {
    self.folder = folder
    self.report = report
  }

  private func begin(_ meta: FrameInfo, _ image: CVPixelBuffer) throws {
    let url = folder.appendingPathComponent("walkthrough.mov")
    let w = try AVAssetWriter(outputURL: url, fileType: .mov)
    w.movieFragmentInterval = CMTime(seconds: 5, preferredTimescale: 600)
    let i = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: meta.pixels[0],
        AVVideoHeightKey: meta.pixels[1],
        AVVideoCompressionPropertiesKey: [
          AVVideoAverageBitRateKey: 7_000_000, AVVideoMaxKeyFrameIntervalKey: 60,
        ],
      ])
    i.expectsMediaDataInRealTime = true
    i.transform = CGAffineTransform(rotationAngle: .pi / 2)
    guard w.canAdd(i) else { throw MediaError("HEVC is unavailable.") }
    w.add(i)
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: i, sourcePixelBufferAttributes: nil)
    guard w.startWriting() else { throw w.error ?? MediaError("Video recording could not start.") }
    w.startSession(atSourceTime: .zero)
    writer = w
    input = i
    let index = folder.appendingPathComponent("video_frames.jsonl")
    try Data().write(to: index)
    log = try FileHandle(forWritingTo: index)
  }
  func append(_ buffer: CVPixelBuffer, _ meta: FrameInfo) {
    guard meta.time > previous + 0.026, gate.wait(timeout: .now()) == .success else { return }
    previous = meta.time
    queue.async { [self] in
      defer { gate.signal() }
      guard !failed else { return }
      do {
        if writer == nil { try begin(meta, buffer) }
        guard writer?.status == .writing else {
          throw writer?.error ?? MediaError("Video interrupted.")
        }
        guard input?.isReadyForMoreMediaData == true else { return }
        if adaptor?.append(
          buffer, withPresentationTime: CMTime(seconds: meta.time, preferredTimescale: 60000))
          == true
        {
          var line = try Files.json(meta, pretty: false)
          line.append(10)
          try log?.write(contentsOf: line)
        } else {
          throw writer?.error ?? MediaError("Could not encode the camera stream.")
        }
      } catch {
        failed = true
        report("Incomplete walkthrough. " + error.localizedDescription)
      }
    }
  }
  func finish() async {
    await withCheckedContinuation { done in
      queue.async { [self] in
        try? log?.close()
        guard let writer, writer.status == .writing else {
          done.resume()
          return
        }
        input?.markAsFinished()
        writer.finishWriting {
          if writer.status != .completed { self.report("Video did not finish saving.") }
          done.resume()
        }
      }
    }
  }
}

enum Photography {
  static let context = CIContext(options: [.cacheIntermediates: false])
  // Sample adjacent luminance differences without converting the entire frame to RGB.
  static func quality(_ buffer: CVPixelBuffer) -> Float {
    guard CVPixelBufferGetPlaneCount(buffer) > 0 else { return 0.5 }
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let raw = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return 0 }
    let ptr = raw.assumingMemoryBound(to: UInt8.self)
    let w = CVPixelBufferGetWidthOfPlane(buffer, 0)
    let h = CVPixelBufferGetHeightOfPlane(buffer, 0)
    let step = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
    var sum = 0
    var edges = 0
    var n = 0
    for y in stride(from: 2, to: h - 2, by: 13) {
      for x in stride(from: 2, to: w - 2, by: 13) {
        let i = y * step + x
        let c = Int(ptr[i])
        sum += c
        n += 1
        edges += abs(
          c * 4 - Int(ptr[i - 1]) - Int(ptr[i + 1]) - Int(ptr[i - step]) - Int(ptr[i + step]))
      }
    }
    guard n > 0 else { return 0 }
    let brightness = Float(sum) / Float(n)
    if brightness < 24 || brightness > 237 { return 0 }
    return min(Float(edges) / Float(n) / 12, 1) * (1 - abs(brightness - 128) / 260)
  }
  static func save(_ f: ARFrame, room: String, id: String, origin: Double, dir: URL) throws -> Shot
  {
    let m = FrameInfo(f, room, origin)
    let quality = quality(f.capturedImage)
    guard m.tracking, quality > 0.07 else {
      throw MediaError("Move slowly and hold the phone steady.")
    }
    let image = CIImage(cvPixelBuffer: f.capturedImage)
    // Store sensor-native pixels. EXIF describes display rotation; K stays in sensor space.
    let path = "photos/" + id + ".jpg"
    guard let cg = context.createCGImage(image, from: image.extent),
      let target = CGImageDestinationCreateWithURL(
        dir.appendingPathComponent(path) as CFURL, "public.jpeg" as CFString, 1, nil)
    else { throw MediaError("Unable to save photo.") }
    CGImageDestinationAddImage(
      target, cg,
      [kCGImagePropertyOrientation: 6, kCGImageDestinationLossyCompressionQuality: 0.91]
        as CFDictionary)
    guard CGImageDestinationFinalize(target) else {
      throw MediaError("Could not write photo. Check available storage.")
    }
    var s = Shot(
      id: id, room: room, file: path, time: m.time, pose: m.pose, intrinsics: m.intrinsics,
      pixels: m.pixels, score: quality)
    if let data = f.sceneDepth {
      let depth = data.depthMap
      let w = CVPixelBufferGetWidth(depth)
      let h = CVPixelBufferGetHeight(depth)
      if CVPixelBufferGetPixelFormatType(depth) == kCVPixelFormatType_DepthFloat32 {
        let path = "depth/" + id + ".f32"
        try unpack(depth, 4).write(to: dir.appendingPathComponent(path), options: .atomic)
        s.depth = path
        s.depthPixels = [w, h]
        if let map = data.confidenceMap, CVPixelBufferGetWidth(map) == w,
          CVPixelBufferGetHeight(map) == h
        {
          let cp = "depth/" + id + ".u8"
          try unpack(map, 1).write(to: dir.appendingPathComponent(cp), options: .atomic)
          s.confidenceMap = cp
        }
      }
    }
    return s
  }
  private static func unpack(_ buffer: CVPixelBuffer, _ bytes: Int) throws -> Data {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let ptr = CVPixelBufferGetBaseAddress(buffer) else {
      throw MediaError("Missing LiDAR map.")
    }
    let width = CVPixelBufferGetWidth(buffer) * bytes
    let height = CVPixelBufferGetHeight(buffer)
    var data = Data(capacity: width * height)
    for y in 0..<height {
      data.append(
        ptr.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(
          to: UInt8.self), count: width)
    }
    return data
  }
}

enum MeshCapture {
  static func write(_ anchors: [ARMeshAnchor], to url: URL) throws {
    let nv = anchors.reduce(0) { $0 + $1.geometry.vertices.count }
    let nf = anchors.reduce(0) { $0 + $1.geometry.faces.count }
    guard nv > 0, nf > 0 else { return }
    let header =
      "ply\nformat binary_little_endian 1.0\ncomment Space Survey meters Z up\nelement vertex \(nv)\nproperty float x\nproperty float y\nproperty float z\nelement face \(nf)\nproperty list uchar int vertex_indices\nend_header\n"
    try Data(header.utf8).write(to: url, options: .atomic)
    let out = try FileHandle(forWritingTo: url)
    defer { try? out.close() }
    try out.seekToEnd()
    for a in anchors {
      let vertices = a.geometry.vertices
      var coords = [Float]()
      coords.reserveCapacity(3 * vertices.count)
      for i in 0..<vertices.count {
        let v = vertices.buffer.contents().advanced(by: vertices.offset + vertices.stride * i)
          .assumingMemoryBound(to: Float.self)
        let p = surveyPoint(xyz(a.transform * SIMD4<Float>(v[0], v[1], v[2], 1)))
        coords.append(contentsOf: [p.x, p.y, p.z])
      }
      try coords.withUnsafeBytes { try out.write(contentsOf: Data($0)) }
    }
    var offset: UInt32 = 0
    for a in anchors {
      let f = a.geometry.faces
      var chunk = Data(capacity: f.count * 13)
      for i in 0..<f.count {
        chunk.append(3)
        for j in 0..<3 {
          let bytes = f.buffer.contents().advanced(by: (3 * i + j) * f.bytesPerIndex)
          let index =
            f.bytesPerIndex == 2 ? UInt32(bytes.load(as: UInt16.self)) : bytes.load(as: UInt32.self)
          var v = (index + offset).littleEndian
          withUnsafeBytes(of: &v) { chunk.append(contentsOf: $0) }
        }
      }
      try out.write(contentsOf: chunk)
      offset += UInt32(a.geometry.vertices.count)
    }
  }
}
