import Foundation
import UIKit

enum Export {
  static let instructions = """
    Reconstruct this existing space as an editable, dimensionally consistent 3D model.
    Start with space_spec.json and the plan. Build floors, walls and openings in meters.
    Treat the measured shell as the starting point. Keep inferred details separate.
    Match views to the camera poses and use photos for materials, color, furniture,
    structure and ceiling details. Inspect door transitions in the walkthrough when available.
    Compare the model against at least three reference cameras and report deviations,
    missing evidence, and uncertain dimensions before making design changes.
    Produce a navigable model, an overhead dimensioned plan and a roofless, oblique
    dollhouse view with near walls cut away. Do not redesign or invent hidden rooms.
    Keep original geometry, props and any proposed changes in separate named collections.
    These are phone estimates. Verify critical clearances on site before fabrication.
    """
  static func spec(_ s: Survey, shots: [Shot], full: Bool, media: [String]) throws -> Data {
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
        "Shot surfaces are estimated frustum matches with simple wall occlusion. Confirm visually."
    }
    struct Spec: Encodable {
      var schema_version = "1.0"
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
    return try Files.json(
      Spec(
        project: s.name, date: s.date, measurements: Measurement(source: source), area_m2: s.area,
        rooms: s.rooms, photos: shots, warnings: s.warnings, files: media.sorted(), archive: full))
  }

  static func prepare(_ s: Survey, full: Bool, root: URL) throws -> [URL] {
    let original = Files.dir(s)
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
    try write("plan.png", Draw.plan(s, photos: true).pngData())
    try write("dollhouse.png", Draw.doll(s, opaque: true).pngData())
    try write("reverse.png", Draw.doll(s, angle: 2.58, opaque: true).pngData())
    let curated = s.curated
    for i in stride(from: 0, to: curated.count, by: 9) {
      let shots = Array(curated[i..<min(i + 9, curated.count)])
      try autoreleasepool {
        try write(
          "contact-\(i/9+1).jpg",
          Draw.sheet(shots, base: original).jpegData(compressionQuality: 0.86))
      }
    }
    var small = [Shot]()
    for var shot in curated {
      try autoreleasepool {
        guard let image = Draw.thumbnail(original.appendingPathComponent(shot.file), size: 1536)
        else { throw MediaError("Missing photo " + shot.id) }
        shot.file = shot.id + ".jpg"
        try write(shot.file, image.jpegData(compressionQuality: 0.86))
        // Compact JPEGs are upright. Keep calibration explicitly tied to the original sensor.
        shot.orientation =
          "upright derivative; pixels and K refer to original. Rotate 90 degrees clockwise and scale to this JPEG."
        shot.depth = nil
        shot.depthPixels = nil
        shot.confidenceMap = nil
        small.append(shot)
      }
    }
    var media: [(String, URL)] = []
    if full && !s.sample { media = try Archive.contents(original).filter { $0.0 != "survey.json" } }
    let names = attachments.map(\.lastPathComponent) + media.map { $0.0 }
    try write("space_spec.json", spec(s, shots: full ? s.shots : small, full: full, media: names))
    guard full else { return attachments }
    let files = attachments.map { ($0.lastPathComponent, $0) } + media
    let size = try files.reduce(Int64(0)) { sum, f in
      sum + Int64(try f.1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
    }
    guard Files.available(out) > size + 32_000_000 else {
      throw MediaError("Free space for a second copy of the survey, or share the compact files.")
    }
    let dest = root.appendingPathComponent("Space-Survey-" + String(s.id.prefix(8)) + ".zip")
    try Archive.zip(files, to: dest)
    return [dest]
  }
}
