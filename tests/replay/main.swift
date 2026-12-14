import Foundation
import RoomPlan
import simd

struct Input: Decodable {
  var rooms: [Room]
  var photos: [Shot]
}
let source = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let decoder = JSONDecoder()
let input = try decoder.decode(
  Input.self, from: Data(contentsOf: source.appendingPathComponent("space_spec.json")))
var survey = Survey(
  name: "Offline fixture", rooms: input.rooms, shots: input.photos, status: "Saved")
for i in survey.rooms.indices {
  let id = survey.rooms[i].id
  if let raw = try? Data(contentsOf: source.appendingPathComponent("roomplan/" + id + ".json")),
    let r = try? decoder.decode(CapturedRoom.self, from: raw)
  {
    survey.rooms[i] = Room(r, id: id, name: "Walkthrough")
  }
}
let start = Date()
print("sections", survey.rooms.compactMap { $0.sections?.map(\.label) })
var result = SurveyEngine.analyze(survey, base: source, makeCloud: false)
let frames = RecordedFrame.read(source)
let crossings = RouteAnalysis.crossings(result, frames: frames)
result.analysis?.crossings = crossings
VideoFrames.consolidate(&result, base: source, frames: frames)
print(
  "frames", frames.count, "matched", result.shots.filter { $0.videoFrame != nil }.count,
  "crossings", crossings.map { $0.times }, "walls", result.analysis!.layout!.adjustedWalls)
for a in result.areas {
  print(
    a.id, a.name, a.members.count, a.ceiling, a.members.first!, a.members.last!,
    result.curated.filter { $0.areaID == a.id }.map(\.id))
}
let checks = result.analysis!
print("seconds", Date().timeIntervalSince(start), "curated", result.curated.count)
print(
  "connections",
  checks.passages.compactMap { $0.opening == nil ? nil : "\($0.from)>\($0.to) \($0.times)" })
print(
  "drift",
  checks.drift.filter { $0.flagged }.map {
    [$0.reference, $0.revisit, String($0.delta), String($0.cells)]
  })
print(
  "views", result.shots.filter { $0.surfaces.isEmpty }.count, "weak", checks.weakParts.count,
  "ceiling", checks.ceilingMap.count)
precondition(Set(result.areas.flatMap(\.members)) == Set(result.shots.map(\.id)))
precondition(result.areas.allSatisfy { a in result.curated.contains { $0.areaID == a.id } })
if CommandLine.arguments.count > 2 {
  try Files.json(result).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
