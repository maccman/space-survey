import AVKit
import SwiftUI

struct Review: View {
  let survey: Survey
  var rename: (Survey) -> Void
  var delete: () -> Void
  @State private var tab = 0
  @State private var part: Part?
  @State private var shot: Shot?
  @State private var exporting = false
  @State private var shared: ShareGroup?
  @State private var temp: URL?
  @State private var exportError: String?
  @State private var estimate: Int64 = 0
  private func startFullExport() {
    guard !processing, shared == nil else { return }
    processing = true
    let s = survey
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "survey-export-" + UUID().uuidString)
    temp = root
    Task {
      defer { processing = false }
      do {
        let urls = try await Task.detached(priority: .userInitiated) {
          try Export.prepare(s, full: true, root: root)
        }.value
        shared = ShareGroup(urls: urls)
      } catch {
        discardExport()
        exportError = error.localizedDescription
      }
    }
  }
  private func discardExport() {
    if let temp { try? Files.fm.removeItem(at: temp) }
    temp = nil
  }
  @State private var renaming = false
  @State private var name = ""
  @State private var plan: UIImage?
  @State private var showMarkers = false
  @State private var playing = false
  @State private var editingAreas = false
  @State private var filter: String?
  @State private var processing = false
  @State private var player: AVPlayer?
  private var url: URL { Files.dir(survey).appendingPathComponent("walkthrough.mov") }
  var body: some View {
    VStack(spacing: 13) {
      VStack(alignment: .leading, spacing: 6) {
        Text(survey.name).font(.title.bold()).tracking(-0.8).lineLimit(2)
        Text(
          summary(survey) + "  ·  "
            + (survey.sample ? "Sample space" : "\(survey.shots.count) views")
        ).font(.subheadline).foregroundStyle(Color.hint)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Picker("View", selection: $tab) {
        Text("Dollhouse").tag(0)
        Text("Plan").tag(1)
        Text("Photos").tag(2)
      }.pickerStyle(.segmented)
      if survey.status == "Recording" {
        Button {
          processing = true
          let input = survey
          Task {
            var output = await Task.detached(priority: .userInitiated) {
              Recovery.complete(input, journal: MeshJournal(Files.dir(input)))
            }.value
            output.status = "Partial"
            output.issues.append("Recovered interrupted session. Review coverage and video.")
            rename(output)
            processing = false
          }
        } label: {
          Label(
            processing ? "Checking saved views…" : "Recover interrupted scan",
            systemImage: "arrow.clockwise")
        }.disabled(processing)
      } else if !survey.areas.isEmpty {
        HStack {
          Button {
            editingAreas = true
          } label: {
            Label("Edit areas", systemImage: "square.split.2x1").font(
              .subheadline.weight(.semibold))
          }
          Spacer()
          if tab == 2 {
            Menu {
              Button("All photos") { filter = nil }
              ForEach(survey.areas) { a in Button(a.name) { filter = a.id } }
            } label: {
              Label(
                survey.areas.first { $0.id == filter }?.name ?? "All photos",
                systemImage: "line.3.horizontal.decrease")
            }
          } else {
            Text(survey.rooms.count > 1 ? "Manual sections" : "Continuous scan").font(.caption)
              .foregroundStyle(Color.hint)
          }
        }
      }
      if tab == 2 {
        gallery
      } else if survey.rooms.isEmpty {
        ContentUnavailableView(
          "No room outline", systemImage: "square.dashed",
          description: Text("Check Photos or export the saved media."))
      } else {
        if tab == 0 {
          ZStack {
            Dollhouse(survey: survey) { part = $0 }.id(survey.analysis?.crossings)
          }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(
            RoundedRectangle(cornerRadius: 18))
          Text("Drag to orbit  ·  Pinch to zoom  ·  Double-tap to reset").font(.caption)
            .foregroundStyle(Color.hint)
        } else {
          ZoomPlan(survey: survey, plan: plan, markers: showMarkers, part: $part, shot: $shot)
          HStack {
            Text(
              showMarkers ? "Tap a camera to see a view" : "Pinch to zoom · Tap a wall or opening"
            )
            .font(.caption).foregroundStyle(Color.hint)
            Spacer()
            if !survey.shots.isEmpty {
              Toggle("Cameras", isOn: $showMarkers).font(.caption).fixedSize()
            }
          }
        }
        if !survey.sample && (!survey.warnings.isEmpty || survey.analysis != nil) {
          NavigationLink {
            ScanNotes(survey: survey, save: rename)
          } label: {
            HStack {
              Label(
                survey.warnings.isEmpty
                  ? "View scan checks" : "Review \(survey.warnings.count) scan notes",
                systemImage: "exclamationmark.triangle")
              Spacer()
              Image(systemName: "chevron.right")
            }.font(.subheadline.weight(.medium)).padding(13).background(
              Color.peach, in: RoundedRectangle(cornerRadius: 15))
          }
        }
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 10) {
            ForEach(survey.rooms) { room in
              NavigationLink {
                RoomDetails(room: room, survey: survey)
              } label: {
                HStack {
                  VStack(alignment: .leading, spacing: 5) {
                    Text(room.name).font(.headline)
                    Text(String(format: "%.1f m²  ·  %d walls", room.area, room.walls.count)).font(
                      .caption
                    ).foregroundStyle(Color.hint)
                  }
                  Spacer(minLength: 10)
                  Image(systemName: "chevron.right").font(.caption.bold())
                }.frame(minWidth: 137).padding(14).background(
                  .white, in: RoundedRectangle(cornerRadius: 16))
              }
            }
          }
        }
      }
      VStack(spacing: 6) {
        Button(action: startFullExport) {
          if processing && temp != nil {
            HStack {
              ProgressView()
              Text("Preparing full archive…")
            }.frame(height: 54)
          } else {
            ActionLabel(title: "Export", icon: "square.and.arrow.up")
          }
        }
        if !survey.sample {
          Text(
            "Full ZIP"
              + (estimate > 0
                ? " · ~" + ByteCountFormatter.string(fromByteCount: estimate, countStyle: .file)
                : "") + " · Includes private media"
          ).font(.caption2).foregroundStyle(Color.hint)
        }
      }
    }.disabled(processing).navigationBarBackButtonHidden(processing).padding(.horizontal, 18)
      .padding(.bottom, 10)
      .background(Color.paper.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if !survey.sample && !processing {
          Menu {
            Button("Other sharing options", systemImage: "square.and.arrow.up") { exporting = true }
            Button("Rename", systemImage: "pencil") {
              name = survey.name
              renaming = true
            }
            Button("Delete", systemImage: "trash", role: .destructive) { delete() }
          } label: {
            Image(systemName: "ellipsis")
          }
        }
      }
      .task(id: survey.id) {
        let s = survey
        estimate = await Task.detached { Export.estimate(s) }.value
      }
      .task(id: survey.analysis) {
        let s = survey
        plan = await Task.detached { Draw.plan(s) }.value
        #if targetEnvironment(simulator)
          if ProcessInfo.processInfo.arguments.contains("-plan") { tab = 1 }
          if ProcessInfo.processInfo.arguments.contains("-export") { startFullExport() }
        #endif
      }
      .sheet(item: $part) { p in PartSheet(p: p, s: survey) }
      .sheet(item: $shot) { p in PhotoPage(s: survey, shot: p) }
      .sheet(isPresented: $editingAreas) {
        AreaEditor(draft: survey) { edited in
          filter = nil
          rename(edited)
        }
      }
      .sheet(item: $shared, onDismiss: discardExport) { ShareFiles(urls: $0.urls) }
      .alert(
        "Export failed",
        isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })
      ) {
        Button("OK") { exportError = nil }
      } message: {
        Text(exportError ?? "")
      }
      .sheet(isPresented: $exporting) { ExportPanel(survey: survey) }
      .sheet(
        isPresented: $playing,
        onDismiss: {
          player?.pause()
          player = nil
        }
      ) {
        VideoPlayer(player: player).ignoresSafeArea().onAppear { player?.play() }
      }
      .alert("Rename space", isPresented: $renaming) {
        TextField("Name", text: $name)
        Button("Save") {
          let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
          if !value.isEmpty {
            var s = survey
            s.name = value
            rename(s)
          }
        }
        Button("Cancel", role: .cancel) {}
      }
  }
  @ViewBuilder var gallery: some View {
    if survey.sample {
      ContentUnavailableView(
        "Sample geometry", systemImage: "camera",
        description: Text("Your captured photos and walkthrough will appear here."))
    } else {
      ScrollView {
        if Files.fm.fileExists(atPath: url.path) {
          Button {
            player = AVPlayer(url: url)
            playing = true
          } label: {
            Label("Play silent walkthrough", systemImage: "play.circle.fill").font(.headline).frame(
              maxWidth: .infinity
            ).padding().background(.white, in: RoundedRectangle(cornerRadius: 16))
          }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 10) {
          ForEach(survey.shots.filter { filter == nil || $0.areaID == filter }) { s in
            Button {
              shot = s
            } label: {
              PhotoTile(s: survey, shot: s)
            }
          }
        }
      }
    }
  }
}

struct RoomDetails: View {
  let room: Room
  let survey: Survey
  @State private var part: Part?
  var body: some View {
    List {
      Section("Estimated area") { Text(String(format: "%.2f m²", room.area)) }
      Section("Measured features") {
        ForEach(Array(room.parts.enumerated()), id: \.offset) { i, p in
          Button {
            part = p
          } label: {
            HStack {
              Text("\(p.label) \(i+1)")
              if p.confidence == "low" {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.coral)
              }
              Spacer()
              Text(metres(p.width)).monospacedDigit()
              Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.hint)
            }
          }
        }
      }
    }.navigationTitle(room.name).sheet(item: $part) { p in PartSheet(p: p, s: survey) }
  }
}
struct PartSheet: View {
  let p: Part
  let s: Survey
  @State private var selected: Shot?
  @State private var plan: UIImage?
  var body: some View {
    NavigationStack {
      List {
        if !s.sample {
          Section("Location") {
            if let plan {
              GeometryReader { g in
                let size = min(g.size.width, g.size.height)
                let map = PlanMap(CGSize(width: size, height: size), s)
                ZStack(alignment: .topLeading) {
                  Image(uiImage: plan).resizable().frame(width: size, height: size)
                  Circle().stroke(Color.coral, lineWidth: 3).frame(width: 23, height: 23).position(
                    map.pt(p.center))
                }.frame(maxWidth: .infinity)
              }.frame(height: 230)
            }
            if let q = s.analysis?.quality.first(where: { $0.part == p.id }) {
              LabeledContent("Surface samples in view", value: "\(Int(q.fraction*100))%")
              LabeledContent("Depth matches", value: String(q.depthHits))
            }
          }.task { plan = await Task.detached { Draw.plan(s) }.value }
        }
        Section("Dimensions") {
          if let raw = s.parts.first(where: { $0.id == p.id }),
            let fit = s.analysis?.layout?.rooms.flatMap(\.parts).first(where: { $0.id == p.id }),
            p.kind == "wall"
          {
            LabeledContent("Measured width", value: metres(raw.width))
            LabeledContent("Squared preview", value: metres(fit.width))
          } else {
            LabeledContent("Width", value: metres(p.width))
          }
          LabeledContent("Height", value: metres(p.height))
          if p.depth > 0 { LabeledContent("Depth", value: metres(p.depth)) }
          LabeledContent(
            "Source",
            value: s.sample
              ? "Sample" : p.confidence == "inferred" ? "Approximate passage" : "RoomPlan estimate")
          if !s.sample { LabeledContent("Detection confidence", value: p.confidence.capitalized) }
        }
        if !s.sample {
          let photos = s.shots.filter { $0.surfaces.contains(p.id) }
          Section("Related views") {
            if photos.isEmpty {
              Text("No matching views.").foregroundStyle(Color.hint)
              if let closest = s.shots.min(by: {
                AreaFinder.distance($0.position, p.center)
                  < AreaFinder.distance($1.position, p.center)
              }) {
                Button("Inspect nearest camera · " + closest.id) { selected = closest }
              }
            }
            ScrollView(.horizontal) {
              LazyHStack {
                ForEach(photos) { item in
                  Button {
                    selected = item
                  } label: {
                    PhotoTile(s: s, shot: item).frame(width: 110)
                  }
                }
              }
            }
          }
        }
      }.navigationTitle(p.label).navigationBarTitleDisplayMode(.inline)
    }.presentationDetents([.medium, .large]).sheet(item: $selected) { item in
      PhotoPage(s: s, shot: item, feature: p.id)
    }
  }
}
struct PhotoTile: View {
  let s: Survey
  let shot: Shot
  @State private var thumb: UIImage?
  var body: some View {
    VStack {
      if let thumb {
        Image(uiImage: thumb).resizable().scaledToFill().frame(height: 131).clipShape(
          RoundedRectangle(cornerRadius: 13))
      } else {
        RoundedRectangle(cornerRadius: 13).fill(.white).frame(height: 131)
      }
      Text(shot.id).font(.caption.monospaced())
    }.contentShape(Rectangle()).accessibilityElement(children: .ignore).accessibilityLabel(shot.id)
      .task(id: shot.id) {
        thumb = await VideoFrames.load(shot, at: Files.dir(s), size: 380)
      }
  }
}
struct PhotoPage: View {
  let s: Survey
  let shot: Shot
  var feature: String?
  @State private var loaded: UIImage?
  @State private var complete = false
  var body: some View {
    NavigationStack {
      VStack {
        if let image = loaded {
          Image(uiImage: image).resizable().scaledToFit().overlay {
            if let crop = shot.evidence?.first(where: { $0.part == feature })?.crop, crop.count == 4
            {
              GeometryReader { g in
                Rectangle().stroke(Color.coral, lineWidth: 3)
                  .frame(
                    width: g.size.width * CGFloat(crop[2]), height: g.size.height * CGFloat(crop[3])
                  )
                  .offset(x: g.size.width * CGFloat(crop[0]), y: g.size.height * CGFloat(crop[1]))
              }
            }
          }
        } else {
          if complete { Text("Photo unavailable") } else { ProgressView() }
        }
        Text("\(shot.room)  ·  \(shot.pixels[0]) × \(shot.pixels[1])  ·  \(Int(shot.time))s").font(
          .subheadline.monospacedDigit())
      }.navigationTitle(shot.id).navigationBarTitleDisplayMode(.inline)
        .task(id: shot.id) {
          loaded = await VideoFrames.load(shot, at: Files.dir(s), size: 4096)
          complete = true
        }
    }
  }
}

struct ShareFiles: UIViewControllerRepresentable {
  var urls: [URL]
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: urls, applicationActivities: nil)
  }
  func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
struct ShareGroup: Identifiable {
  let id = UUID()
  let urls: [URL]
}
struct ExportPanel: View {
  let survey: Survey
  @Environment(\.dismiss) private var dismiss
  @State private var busy = false
  @State private var share: ShareGroup?
  @State private var files: [URL] = []
  @State private var error: String?
  @State private var folders: [URL] = []
  @State private var choosing = false
  @State private var reviewing = false
  @State private var chosen = Set<String>()
  @State private var approval = Approval()
  @State private var initialized = false
  var body: some View {
    NavigationStack {
      List {
        if survey.sample {
          Text(
            "This sample contains geometry only. Photos, video and LiDAR data are included with real scans."
          ).font(.subheadline)
        }
        if busy {
          HStack(spacing: 12) {
            ProgressView()
            Text("Preparing files…")
          }
        }
        if let error { Text(error).foregroundStyle(.red) }
        Section {
          if !survey.shots.isEmpty {
            Button {
              choosing = true
            } label: {
              Label("Choose photos · \(chosen.count) selected", systemImage: "checkmark.circle")
            }
          }
          Button {
            prepare(false)
          } label: {
            Label("Compact handoff", systemImage: "photo.on.rectangle.angled").font(.headline)
          }
        } footer: {
          Text(
            "Select attachments for chat. Includes the plan, cutaways, curated images, measurements and a reconstruction prompt."
          )
        }
        Section {
          Button {
            prepare(true)
          } label: {
            Label("Full archive", systemImage: "doc.zipper").font(.headline)
          }
        } footer: {
          Text(
            "Includes the walkthrough, high-resolution photos, unmatched views, depth, camera poses and room geometry. Private copy masks do not apply."
          )
        }
        if !survey.sample {
          Section {
            Button {
              reviewing = true
            } label: {
              Label("Review and mask media", systemImage: "hand.raised")
            }
            Button {
              prepare(true, privateCopy: true)
            } label: {
              Label("Reviewed ZIP · \(approval.masks.count) photos", systemImage: "lock.doc").font(
                .headline)
            }
          } footer: {
            Text(
              "Includes the layout and only the images you approve. Unapproved video frames are black. Without approved intervals, video is omitted. No originals, depth maps or colored point clouds."
            )
          }
        }
        if !files.isEmpty {
          Section("Chat attachments") {
            Button("Share all \(files.count) files") { share = ShareGroup(urls: files) }
            ForEach(files, id: \.self) { url in
              Button {
                share = ShareGroup(urls: [url])
              } label: {
                HStack {
                  Text(url.lastPathComponent)
                  Spacer()
                  Image(systemName: "square.and.arrow.up")
                }
              }
            }
          }
        }
        Section {
          Text(
            "Review the images and video before sharing. Your survey stays on this device until you choose a destination."
          ).font(.footnote).foregroundStyle(Color.hint)
        }
      }.disabled(busy).navigationTitle("Export").toolbar {
        Button("Done") { dismiss() }.disabled(busy)
      }
    }.tint(.ink).interactiveDismissDisabled(busy)
      .onAppear {
        if !initialized {
          chosen = Set(survey.curated.map(\.id))
          initialized = true
        }
      }
      .sheet(isPresented: $choosing, onDismiss: { files = [] }) {
        SelectionReview(survey: survey, privateCopy: false, approval: $approval, chosen: $chosen)
      }
      .sheet(isPresented: $reviewing) {
        SelectionReview(survey: survey, privateCopy: true, approval: $approval, chosen: $chosen)
      }
      .sheet(item: $share) { group in ShareFiles(urls: group.urls) }
      .onDisappear {
        if !busy && share == nil && !choosing && !reviewing {
          for folder in folders { try? Files.fm.removeItem(at: folder) }
        }
      }
  }
  private func prepare(_ full: Bool, privateCopy: Bool = false) {
    busy = true
    error = nil
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "survey-export-" + UUID().uuidString)
    folders.append(root)
    var draft = survey
    if !full { draft.selection = draft.shots.map(\.id).filter { chosen.contains($0) } }
    let s = draft
    let approved = privateCopy ? approval : nil
    if privateCopy { files = [] }
    Task {
      defer { busy = false }
      do {
        let urls = try await Task.detached(priority: .userInitiated) {
          var masked: URL?
          if let approved, !approved.video.isEmpty {
            try Files.fm.createDirectory(at: root, withIntermediateDirectories: true)
            let target = root.appendingPathComponent("reviewed.mov")
            try await ReviewedVideo.write(
              Files.dir(s).appendingPathComponent("walkthrough.mov"), to: target,
              ranges: approved.video)
            masked = target
          }
          return try Export.prepare(
            s, full: full, root: root, approval: approved, reviewedMovie: masked)
        }.value
        if full { share = ShareGroup(urls: urls) } else { files = urls }
      } catch { self.error = error.localizedDescription }
    }
  }
}
private struct ZoomPlan: View {
  let survey: Survey
  let plan: UIImage?
  let markers: Bool
  @Binding var part: Part?
  @Binding var shot: Shot?
  @State private var zoom: CGFloat = 1
  @State private var initial: CGFloat = 1
  @State private var offset: CGSize = .zero
  @State private var start: CGSize = .zero
  func clamp(_ d: CGSize, _ edge: CGFloat) -> CGSize {
    let limit = (zoom - 1) * edge / 2
    return CGSize(
      width: max(-limit, min(limit, d.width)), height: max(-limit, min(limit, d.height)))
  }
  func views(_ map: PlanMap) -> [Shot] {
    var chosen = [Shot]()
    for v in (survey.areas.isEmpty ? survey.shots : survey.curated) {
      let a = map.pt(v.position)
      if !chosen.contains(where: {
        let b = map.pt($0.position)
        return hypot(a.x - b.x, a.y - b.y) < 28
      }) {
        chosen.append(v)
      }
    }
    return chosen
  }
  var body: some View {
    GeometryReader { g in
      let edge = min(g.size.width, g.size.height)
      let size = edge * zoom
      let map = PlanMap(CGSize(width: size, height: size), survey)
      ZStack(alignment: .topLeading) {
        if let plan {
          Image(uiImage: plan).resizable().frame(width: size, height: size)
            .onTapGesture(count: 2) {
              zoom = 1
              initial = 1
              offset = .zero
              start = .zero
            }
            .onTapGesture { pt in part = map.nearest(pt, survey.fitted.parts) }
        }
        if markers {
          ForEach(views(map)) { v in
            Button {
              shot = v
            } label: {
              Image(systemName: "camera.circle.fill").symbolRenderingMode(.palette).foregroundStyle(
                .white, Color.ink
              ).font(.system(size: 23)).frame(width: 28, height: 28)
            }.accessibilityLabel("View photo " + v.id).position(map.pt(v.position))
          }
        }
      }.frame(width: size, height: size).offset(offset).frame(width: edge, height: edge)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .simultaneousGesture(
          MagnifyGesture().onChanged { value in
            zoom = min(6, max(1, initial * value.magnification))
            let factor = zoom / initial
            let x = (value.startAnchor.x - 0.5) * edge
            let y = (value.startAnchor.y - 0.5) * edge
            offset = clamp(
              CGSize(
                width: x + (start.width - x) * factor, height: y + (start.height - y) * factor),
              edge)
          }.onEnded { _ in
            initial = zoom
            start = offset
          }
        )
        .simultaneousGesture(
          DragGesture().onChanged { v in
            offset = clamp(
              CGSize(
                width: start.width + v.translation.width,
                height: start.height + v.translation.height), edge)
          }.onEnded { _ in start = offset }
        ).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}
