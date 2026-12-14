import Foundation
import ImageIO

enum Recovery {
  static func checkpoint(_ shot: Shot, in dir: URL) throws {
    let journal = dir.appendingPathComponent(".journal")
    try Files.fm.createDirectory(at: journal, withIntermediateDirectories: true)
    try Files.json(shot, pretty: false).write(
      to: journal.appendingPathComponent(shot.id), options: .atomic)
  }
  static func snapshot(_ model: Room, at dir: URL) {
    try? Files.json(model, pretty: false).write(
      to: dir.appendingPathComponent(".outline"), options: .atomic)
  }
  static func restore(_ survey: inout Survey, at dir: URL) {
    let fm = Files.fm
    let decoder = JSONDecoder()
    if let data = try? Data(contentsOf: dir.appendingPathComponent(".outline")),
      let room = try? decoder.decode(Room.self, from: data), !room.walls.isEmpty,
      !survey.rooms.contains(where: { $0.id == room.id })
    {
      survey.rooms.append(room)
      survey.issues.append("Last outline recovered from a live preview. Verify the final area.")
    }
    var index = Dictionary(survey.shots.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    for file
      in (try? fm.contentsOfDirectory(
        at: dir.appendingPathComponent(".journal"), includingPropertiesForKeys: nil,
        options: .skipsHiddenFiles)) ?? []
    {
      if let data = try? Data(contentsOf: file),
        let shot = try? decoder.decode(Shot.self, from: data), index[shot.id] == nil
      {
        index[shot.id] = shot
      }
    }
    var lost = 0
    func size(_ path: String) -> Int? {
      try? dir.appendingPathComponent(path).resourceValues(forKeys: [.fileSizeKey]).fileSize
    }
    survey.shots = index.values.compactMap { v in
      var s = v
      let image = dir.appendingPathComponent(s.file)
      guard let src = CGImageSourceCreateWithURL(image as CFURL, nil),
        CGImageSourceGetStatus(src) == .statusComplete, CGImageSourceGetCount(src) > 0
      else {
        lost += 1
        return nil
      }
      if let dims = s.depthPixels, dims.count == 2, let d = s.depth,
        size(d) == dims[0] * dims[1] * 4
      {
        if let c = s.confidenceMap, size(c) != dims[0] * dims[1] {
          s.confidenceMap = nil
          lost += 1
        }
      } else if s.depth != nil {
        s.depth = nil
        s.confidenceMap = nil
        s.depthPixels = nil
        lost += 1
      }
      return s
    }.sorted { $0.time < $1.time }
    let photos =
      (try? fm.contentsOfDirectory(atPath: dir.appendingPathComponent("photos").path)) ?? []
    lost += photos.filter { $0.hasSuffix(".jpg") && index[String($0.dropLast(4))] == nil }.count
    if lost > 0 {
      survey.issues.append(
        "\(lost) incomplete or unindexed media items omitted after interruption.")
    }
  }
  static func complete(_ initial: Survey, journal: MeshJournal) -> Survey {
    let dir = Files.dir(initial)
    var result = SurveyEngine.analyze(initial, base: dir)
    let frames = RecordedFrame.read(dir)
    let crossings = RouteAnalysis.crossings(result, frames: frames)
    result.analysis?.crossings = crossings
    VideoFrames.consolidate(&result, base: dir, frames: frames)
    do {
      let summary = try journal.finish(result)
      result.analysis?.mesh = summary
      if let error = journal.error {
        result.issues.append("Some mesh updates could not be saved. " + error)
      }
    } catch { result.issues.append("Partial mesh. " + error.localizedDescription) }
    return result
  }
  static func clearAfterSave(_ survey: Survey) {
    let dir = Files.dir(survey)
    VideoFrames.retireVerified(survey, base: dir)
    for key in [".journal", ".outline"] {
      try? Files.fm.removeItem(at: dir.appendingPathComponent(key))
    }
    if let m = survey.analysis?.mesh, m.faces > 0 {
      try? Files.fm.removeItem(at: dir.appendingPathComponent(".anchors"))
    }
  }
}
