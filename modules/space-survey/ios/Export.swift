import Foundation
import UIKit

enum Export {
  static let instructions = """
    Reconstruct this existing space as an editable, dimensionally consistent 3D model.
    Start with space_spec.json and the plan. Build floors, walls and openings in meters.
    Treat the measured shell as the starting point. Keep inferred details separate.
    Use analysis.areas to group the views. They are suggested or edited uses of space.
    Preserve room geometry once. Treat view transitions without openings as hypotheses.
    Use analysis.layout.rooms for the squared layout. Keep the raw rooms for comparison.
    Treat analysis.crossings as possible passages. A confirmation verifies a connection only.
    For videoFrame views, extract the exact movie frame using presentationTime. Keep its depth pairing.
    When merging tiles, use the vertex and face ranges in mesh_anchors.json. Mesh positions are already in survey space.
    Check analysis.drift before registering repeated views. No pose corrections were applied.
    Prefer the depth-cloud.ply and original maps where mesh.ply is partial. Keep unknown areas open.
    Match views to the camera poses and use photos for materials, color, furniture,
    structure and ceiling details. Inspect door transitions in the walkthrough when available.
    Compare the model against at least three reference cameras and report deviations,
    missing evidence, and uncertain dimensions before making design changes.
    Produce a navigable model, an overhead dimensioned plan and a roofless, oblique
    dollhouse view with near walls cut away. Do not redesign or invent hidden rooms.
    Keep original geometry, props and any proposed changes in separate named collections.
    These are phone estimates. Verify critical clearances on site before fabrication.
    """
  static func spec(_ s: Survey, shots: [Shot], full: Bool, media: [String], reviewed: Bool = false)
    throws -> Data
  {
    struct Coordinate: Encodable {
      let handedness = "right handed, Z up"
      let origin =
        "Initial AR tracking origin. Floor elevations are explicit in each polygon and may be negative."
      let ar_to_survey =
        "[x, -z, y]. ARKit and native RoomPlan data use Y up. No compass alignment."
      let survey_to_gltf = "[x, z, -y]"
      let camera =
        "pose = camera-to-survey 4x4, column-major. Camera looks along -Z with +Y up. Position = elements 12...14."
      let intrinsics =
        "[fx,fy,cx,cy] in original pixels. Pixel axes right and down, origin top left. Apply EXIF right rotation only for display."
      let depth =
        "Raw row-major float32 little-endian meters at depthPixels [w,h]. Scale K to depth resolution. Ignore nonfinite/zero. Optional uint8 confidence 0 low, 1 medium, 2 high."
      let time =
        "Seconds from first AR frame, matching video presentation time. Frames marked transition cover doorways or processing."
    }
    struct Measurement: Encodable {
      let source: String
      let span =
        "Part center and corners in survey coordinates. Endpoints = center ± width/2 × axis. Height along Z. Depth along Z cross axis. Zero wall depth means unknown thickness."
      let confidence =
        "RoomPlan classification confidence, not a length tolerance. Curved spans are approximated in the preview."
      let visibility =
        "Surface samples use calibrated depth and wall cutouts. Evidence crops use upright normalized x,y,width,height. Glass and occlusion can cause mismatches. Confirm visually."
    }
    struct Spec: Encodable {
      var schema_version = "1.2"
      var media_lookup =
        "A videoFrame references the exact decoded movie presentationTime in seconds and zero-based logIndex in video_frames.jsonl. Decode in sensor orientation. Otherwise file is a JPEG. Use analysis.layout for aligned architecture and rooms for raw dimensions."
      var selected_views: [String]
      let analysis: Analysis?
      let reviewed_copy: Bool
      let photo_count: Int
      let file_count: Int
      let project: String
      let date: Date
      let units = "meters"
      let coordinate_system = Coordinate()
      let measurements: Measurement
      let area_m2: Float
      let rooms: [Room]
      let photos: [Shot]
      let warnings: [String]
      let files: [String]
      let archive: Bool
    }
    let source = s.sample ? "Synthetic demonstration" : "Apple RoomPlan (LiDAR and camera)"
    var analysis = s.analysis
    if analysis?.layout != nil { analysis?.layout?.rooms = s.fitted.rooms }
    if !full || reviewed, var a = analysis {
      let ids = Set(shots.map(\.id))
      for k in a.areas.indices { a.areas[k].members.removeAll { !ids.contains($0) } }
      for k in a.passages.indices { a.passages[k].photos.removeAll { !ids.contains($0) } }
      if var links = a.crossings {
        for k in links.indices { links[k].photos.removeAll { !ids.contains($0) } }
        a.crossings = links
      }
      analysis = a
    }
    return try Files.json(
      Spec(
        selected_views: s.curated.map(\.id).filter(Set(shots.map(\.id)).contains),
        analysis: analysis, reviewed_copy: reviewed, photo_count: shots.count,
        file_count: media.count + 1,
        project: s.name, date: s.date, measurements: Measurement(source: source), area_m2: s.area,
        rooms: s.rooms, photos: shots, warnings: s.warnings, files: media.sorted(), archive: full))
  }

  static func estimate(_ s: Survey) -> Int64 {
    guard !s.sample, let files = try? Archive.contents(Files.dir(s)) else { return 0 }
    let bytes = files.reduce(Int64(0)) { sum, pair in
      sum + Int64((try? pair.1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
    return bytes + 2_000_000
  }

  static func prepare(
    _ input: Survey, full: Bool, root: URL, approval: Approval? = nil, reviewedMovie: URL? = nil
  ) throws -> [URL] {
    var s = input
    if let approval {
      s.selection = s.shots.filter { approval.masks[$0.id] != nil }.map(\.id)
      s.name = "Reviewed space"
    }
    let original = Files.dir(s)
    if full && approval == nil && !s.sample && Files.available(original) < estimate(s) + 32_000_000
    {
      throw MediaError(
        "Free up storage for a copy of the survey or choose a compact export from the menu.")
    }
    if full && approval == nil && !s.sample && !s.shots.contains(where: { $0.videoFrame != nil }) {
      VideoFrames.consolidate(&s, base: original, frames: RecordedFrame.read(original))
    }
    let out = root.appendingPathComponent("attachments")
    try Files.fm.createDirectory(at: out, withIntermediateDirectories: true)
    var attachments = [URL]()
    func write(_ name: String, _ data: Data?) throws {
      guard let data else { throw MediaError("Could not render " + name) }
      let url = out.appendingPathComponent(name)
      try data.write(to: url, options: .atomic)
      attachments.append(url)
    }
    let header = s.sample ? "SAMPLE ONLY. Synthetic rooms.\n\n" : ""
    try write("reconstruct.txt", Data((header + instructions).utf8))
    try write("plan.png", Draw.plan(s).pngData())
    try write("dollhouse.png", Draw.doll(s, opaque: true).pngData())
    try write("reverse.png", Draw.doll(s, angle: 2.58, opaque: true).pngData())
    let curated = s.curated
    var small = [Shot]()
    for var shot in curated {
      try autoreleasepool {
        guard let image = VideoFrames.image(shot, at: original, size: 1536)
        else { throw MediaError("Missing photo " + shot.id) }
        shot.videoFrame = nil
        shot.file = shot.id + ".jpg"
        let rendered = try approval?.render(image, id: shot.id) ?? image
        try write(shot.file, rendered.jpegData(compressionQuality: 0.86))
        // Compact JPEGs are upright. Keep calibration explicitly tied to the original sensor.
        shot.orientation =
          "upright derivative; pixels and K refer to original. Rotate 90 degrees clockwise and scale to this JPEG."
        shot.depth = nil
        shot.depthPixels = nil
        shot.confidenceMap = nil
        small.append(shot)
      }
    }
    // Contact sheets must always derive from the exact JPEGs being shared.
    for i in stride(from: 0, to: small.count, by: 9) {
      let shots = Array(small[i..<min(i + 9, small.count)])
      try autoreleasepool {
        try write(
          "contact-\(i/9+1).jpg", Draw.sheet(shots, base: out).jpegData(compressionQuality: 0.86))
      }
    }
    // The ZIP uses the movie or a single full-resolution original for each view.
    if full && approval == nil {
      attachments.removeAll { $0.lastPathComponent.hasPrefix("P") && $0.pathExtension == "jpg" }
      if s.shots.contains(where: { $0.videoFrame != nil })
        && !Files.fm.fileExists(atPath: original.appendingPathComponent("video_frames.jsonl").path)
      {
        throw MediaError("Missing walkthrough timing data.")
      }
    }
    var media = [(String, URL)]()
    if full && !s.sample && approval == nil {
      let expected = Set(
        s.shots.flatMap { [$0.file, $0.depth, $0.confidenceMap].compactMap { $0 } })
      let extras = Set([
        "mesh.ply", "depth-cloud.ply", "mesh_anchors.json", "walkthrough.mov", "video_frames.jsonl",
      ])
      media = try Archive.contents(original).filter { file, _ in
        expected.contains(file) || extras.contains(file)
          || (file.hasPrefix("roomplan/") && (file.hasSuffix(".json") || file.hasSuffix(".usdz")))
      }
      let missing = expected.subtracting(media.map { $0.0 })
      guard missing.isEmpty else {
        throw MediaError(
          "Missing \(missing.count) indexed media files. Use the compact handoff or recover the interrupted scan."
        )
      }
    }
    if let reviewedMovie, approval != nil { media.append(("reviewed.mov", reviewedMovie)) }
    var names = attachments.map(\.lastPathComponent) + media.map { $0.0 }
    if full { names.append("checksums.json") }
    try write(
      "space_spec.json",
      spec(
        s, shots: full && approval == nil ? s.shots : small, full: full, media: names,
        reviewed: approval != nil))
    guard full else { return attachments }
    var files = attachments.map { ($0.lastPathComponent, $0) } + media
    try write("checksums.json", Integrity.manifest(files))
    files.append(("checksums.json", out.appendingPathComponent("checksums.json")))
    let size = try files.reduce(Int64(0)) { sum, f in
      sum + Int64(try f.1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
    }
    guard Files.available(out) > size + 32_000_000 else {
      throw MediaError("Free space for a second copy of the survey, or share the compact files.")
    }
    let dest = root.appendingPathComponent(
      (approval == nil ? "Space-Survey-" : "Reviewed-") + String(s.id.prefix(8)) + ".zip")
    try Archive.zip(files, to: dest)
    return [dest]
  }
}
