import AVKit
import SwiftUI

extension Survey {
  mutating func splitArea(_ id: String, before photo: String) {
    guard var a = analysis, let i = a.areas.firstIndex(where: { $0.id == id }),
      let j = a.areas[i].members.firstIndex(of: photo), j > 0
    else { return }
    let ids = Array(a.areas[i].members[j...])
    a.areas[i].members.removeSubrange(j...)
    func center(_ ids: [String]) -> P {
      let set = Set(ids)
      let points = shots.filter { set.contains($0.id) }.map { $0.subject ?? $0.position }
      return points.reduce(P.zero, +) / Float(max(1, points.count))
    }
    let pos = center(a.areas[i].members)
    a.areas[i].center = pos
    a.areas.insert(
      SurveyArea(
        id: "A-" + String(UUID().uuidString.prefix(8)), name: "Area \(a.areas.count+1)",
        center: center(ids), source: "Manual split", members: ids), at: i + 1)
    analysis = a
    selection = nil
    AreaFinder.rebuild(&self)
  }
  mutating func joinArea(_ id: String, into target: String) {
    guard var a = analysis, id != target, let i = a.areas.firstIndex(where: { $0.id == id }),
      let k = a.areas.firstIndex(where: { $0.id == target })
    else { return }
    let set = Set(a.areas[k].members + a.areas[i].members)
    a.areas[k].members = shots.filter { set.contains($0.id) }.map(\.id)
    a.areas[k].source = "Manual merge"
    a.areas.remove(at: i)
    analysis = a
    selection = nil
    AreaFinder.rebuild(&self)
  }
}

struct AreaEditor: View {
  @State var draft: Survey
  let save: (Survey) -> Void
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      List {
        Section {
          ForEach(draft.areas) { zone in
            NavigationLink {
              AreaDetail(draft: $draft, id: zone.id)
            } label: {
              HStack {
                if let item = draft.shots.first(where: { $0.areaID == zone.id }) {
                  Thumbnail(s: draft, shot: item).frame(width: 58, height: 65)
                }
                VStack(alignment: .leading, spacing: 4) {
                  Text(zone.name).font(.headline)
                  Text("\(zone.members.count) photos · \(zone.source)").font(.caption)
                    .foregroundStyle(Color.hint)
                }
              }
            }
          }
        } footer: {
          Text(
            "Rename areas, split a sequence or merge return visits. Your measured walls and original photos stay unchanged."
          )
        }
        if let links = draft.analysis?.passages, !links.isEmpty {
          Section("Suggested connections") {
            ForEach(links.indices, id: \.self) { i in
              let l = links[i]
              Label {
                VStack(alignment: .leading) {
                  Text(name(l.from) + " ↔ " + name(l.to))
                  Text(
                    l.opening == nil ? "View transition" : "\(l.times.count) doorway crossing(s)"
                  ).font(.caption).foregroundStyle(Color.hint)
                }
              } icon: {
                Image(
                  systemName: l.opening == nil ? "arrow.left.arrow.right" : "door.left.hand.open")
              }
            }
          }
        }
      }.navigationTitle("Areas").toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            save(draft)
            dismiss()
          }
        }
      }
    }.tint(.ink)
  }
  func name(_ id: String) -> String { draft.areas.first { $0.id == id }?.name ?? id }
}
struct Thumbnail: View {
  let s: Survey, shot: Shot
  @State private var image: UIImage?
  var body: some View {
    GeometryReader { g in
      if let image {
        Image(uiImage: image).resizable().scaledToFill().frame(
          width: g.size.width, height: g.size.height
        ).clipped()
      } else {
        Color.paper
      }
    }.clipShape(RoundedRectangle(cornerRadius: 9)).task(id: shot.id) {
      image = await Task.detached { VideoFrames.image(shot, at: Files.dir(s), size: 280) }.value
    }
  }
}
struct AreaDetail: View {
  @Binding var draft: Survey
  let id: String
  @Environment(\.dismiss) var dismiss
  @State private var split: Shot?
  @State private var title = ""
  var body: some View {
    List {
      if let zone = draft.areas.first(where: { $0.id == id }) {
        Section("Area name") {
          TextField("Name", text: $title).onChange(of: title) { _, value in
            if let i = draft.areas.firstIndex(where: { $0.id == id }),
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
              draft.analysis?.areas[i].name = String(value.prefix(40))
            }
          }
          LabeledContent("Ceiling", value: zone.ceiling)
        }
        if draft.areas.count > 1 {
          Menu("Merge into another area", systemImage: "arrow.triangle.merge") {
            ForEach(draft.areas.filter { $0.id != id }) { other in
              Button(other.name) {
                draft.joinArea(id, into: other.id)
                dismiss()
              }
            }
          }
        }
        Section {
          ForEach(draft.shots.filter { $0.areaID == id }) { s in
            Button {
              split = s
            } label: {
              HStack {
                Thumbnail(s: draft, shot: s).frame(width: 76, height: 84)
                VStack(alignment: .leading) {
                  Text(s.id).font(.headline)
                  Text("\(Int(s.time))s · \(s.surfaces.count) features").font(.caption)
                }
                Spacer()
                if s.id != zone.members.first { Image(systemName: "scissors") }
              }
            }.disabled(s.id == zone.members.first)
          }
        } header: {
          Text("Split at a photo")
        } footer: {
          Text("The selected photo and all later photos in this area move into a new area.")
        }
      }
    }.navigationTitle("Edit area").navigationBarTitleDisplayMode(.inline)
      .onAppear { title = draft.areas.first { $0.id == id }?.name ?? "" }
      .confirmationDialog(
        "Start a new area here?",
        isPresented: Binding(get: { split != nil }, set: { if !$0 { split = nil } }),
        titleVisibility: .visible, presenting: split
      ) { v in
        Button("Split at " + v.id) {
          draft.splitArea(id, before: v.id)
          dismiss()
        }
      }
  }
}
struct ScanNotes: View {
  let survey: Survey
  let save: (Survey) -> Void
  @State private var player: AVPlayer?
  @State private var playing = false
  func setPassage(_ link: RouteCrossing, _ value: Bool?) {
    var draft = survey
    guard let i = draft.analysis?.crossings?.firstIndex(where: { $0.id == link.id }) else { return }
    draft.analysis?.crossings?[i].confirmed = value
    save(draft)
  }
  @ViewBuilder func passage(_ link: RouteCrossing) -> some View {
    Section("Possible doorway") {
      CeilingPlan(survey: survey, patches: [], marker: link.center)
      Text(
        "Your route crossed this wall in both directions. The opening in the preview uses an estimated width of up to 90 cm and height of up to 2.1 m."
      ).font(.footnote)
      HStack {
        ForEach(Array(link.photos.prefix(2).enumerated()), id: \.offset) { _, id in
          if let shot = survey.shots.first(where: { $0.id == id }) {
            Button {
              photo = shot
            } label: {
              PhotoTile(s: survey, shot: shot)
            }.buttonStyle(.borderless)
          }
        }
      }
      ForEach(link.times, id: \.self) { t in
        Button {
          let v = AVPlayer(url: Files.dir(survey).appendingPathComponent(VideoFrames.movie))
          v.seek(to: CMTime(seconds: max(0, t - 2), preferredTimescale: 600))
          player = v
          playing = true
        } label: {
          Label(
            String(format: "Watch pass at %d:%02d", Int(t) / 60, Int(t) % 60),
            systemImage: "play.circle")
        }
      }
      if let accepted = link.confirmed {
        Label(accepted ? "Opening added to preview" : "Wall kept", systemImage: "checkmark")
        Button("Undo decision") { setPassage(link, nil) }
      } else {
        Button("Add opening to preview") { setPassage(link, true) }
        Button("Keep wall") { setPassage(link, false) }
      }
    }
  }
  @State private var part: Part?
  @State private var photo: Shot?
  var body: some View {
    List {
      if survey.analysis == nil {
        ForEach(survey.warnings.indices, id: \.self) { i in Text(survey.warnings[i]) }
      } else if let a = survey.analysis {
        ForEach(survey.issues.indices, id: \.self) { i in Text(survey.issues[i]) }
        if let fit = a.layout {
          Section("Squared layout") {
            LabeledContent("Walls aligned", value: String(fit.adjustedWalls))
            LabeledContent("Largest endpoint shift", value: metres(fit.maxShift))
            Text(
              "The plan and dollhouse use a shared alignment. Tap a wall to compare its width with the original measurement."
            ).font(.footnote)
          }
        }
        ForEach(a.crossings ?? []) { link in passage(link) }
        if let m = a.mesh {
          Section("Reconstruction") {
            LabeledContent("Mesh", value: m.partial ? "Partial" : "Across route")
            LabeledContent("Saved mesh tiles", value: "\(m.anchors)")
            LabeledContent("Depth points", value: a.cloudPoints.formatted())
            if m.partial {
              Text(
                "Use the depth cloud alongside the mesh. Some areas have little or no mesh coverage."
              ).font(.footnote)
            }
          }
        }
        let flags = a.drift.filter(\.flagged)
        if !flags.isEmpty {
          Section("Repeat visits") {
            ForEach(flags.indices, id: \.self) { i in
              let check = flags[i]
              VStack(alignment: .leading, spacing: 7) {
                Text(check.message)
                CeilingPlan(survey: survey, patches: [], marker: check.center)
                HStack {
                  ForEach([check.reference, check.revisit], id: \.self) { id in
                    if let s = survey.shots.first(where: { $0.id == id }) {
                      Button {
                        photo = s
                      } label: {
                        PhotoTile(s: survey, shot: s)
                      }.buttonStyle(.borderless)
                    }
                  }
                }
              }
            }
          }
        }
        Section("Walls and openings") {
          let weak = survey.parts.filter {
            a.weakParts.contains($0.id)
              || (($0.kind == "wall" || $0.aperture) && $0.confidence == "low")
          }
          if weak.isEmpty { Text("No missing architectural views flagged.") }
          ForEach(weak) { p in
            Button {
              part = p
            } label: {
              VStack(alignment: .leading, spacing: 5) {
                Label(p.label + " · " + metres(p.width), systemImage: "scope")
                Text(
                  a.weakParts.contains(p.id)
                    ? "Capture both ends from further back." : "Check the detected boundary."
                ).font(.caption).foregroundStyle(Color.hint)
              }
            }
          }
        }
        Section("Ceilings") {
          CeilingPlan(survey: survey, patches: a.ceilingMap)
          Text(
            "Blue patches show high, level surfaces seen by LiDAR. Tall cabinets may also appear."
          ).font(.footnote).foregroundStyle(Color.hint)
          ForEach(a.areas) { z in
            LabeledContent(z.name, value: z.ceiling)
          }
          Text(
            "Tilt up in each area with missing or partial coverage. Coverage uses observed overhead patches."
          ).font(.footnote)
        }
        Section("Uncertain objects") {
          ForEach(
            survey.parts.filter { $0.confidence == "low" && $0.kind != "wall" && !$0.aperture }
          ) { p in
            Button {
              part = p
            } label: {
              Label(p.label + " · " + metres(p.width), systemImage: "shippingbox")
            }
          }
        }
      }
    }.navigationTitle("Scan notes")
      .sheet(
        isPresented: $playing,
        onDismiss: {
          player?.pause()
          player = nil
        }
      ) { VideoPlayer(player: player).onAppear { player?.play() } }
      .sheet(item: $part) { p in PartSheet(p: p, s: survey) }
      .sheet(item: $photo) { v in PhotoPage(s: survey, shot: v) }
  }
}

private struct CeilingPlan: View {
  let survey: Survey
  let patches: [P]
  var marker: P? = nil
  var body: some View {
    Canvas { context, size in
      let map = PlanMap(size, survey, margin: 0.06)
      let unit = max(CGFloat(1.5), 0.45 * map.scale)
      for p in patches {
        let c = map.pt(p)
        let patch = CGRect(x: c.x - unit / 2, y: c.y - unit / 2, width: unit, height: unit)
        context.fill(Path(patch), with: .color(.blue.opacity(0.36)))
      }
      for r in survey.fitted.rooms {
        for wall in r.walls {
          var path = Path()
          path.move(to: map.pt(wall.start))
          path.addLine(to: map.pt(wall.end))
          context.stroke(path, with: .color(.ink), lineWidth: 1.7)
        }
      }
      if let marker {
        let c = map.pt(marker)
        let ring = Path(ellipseIn: CGRect(x: c.x - 8, y: c.y - 8, width: 16, height: 16))
        context.fill(ring, with: .color(.white))
        context.stroke(ring, with: .color(.coral), lineWidth: 4)
      }
    }.frame(height: 176).accessibilityLabel(
      marker == nil ? "Observed ceiling coverage" : "Location on plan")
  }
}
