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
  @State private var renaming = false
  @State private var name = ""
  @State private var plan: UIImage?
  @State private var showMarkers = true
  @State private var playing = false
  @State private var player: AVPlayer?
  private var url: URL { Files.dir(survey).appendingPathComponent("walkthrough.mov") }
  var body: some View {
    VStack(spacing: 13) {
      VStack(alignment: .leading, spacing: 6) {
        Text(survey.name).font(.title.bold()).tracking(-0.8).lineLimit(2)
        Text(
          summary(survey) + "  ·  "
            + (survey.sample ? "Sample space" : "\(survey.shots.count) photos")
        ).font(.subheadline).foregroundStyle(Color.hint)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Picker("View", selection: $tab) {
        Text("Dollhouse").tag(0)
        Text("Plan").tag(1)
        Text("Photos").tag(2)
      }.pickerStyle(.segmented)
      if tab == 2 {
        gallery
      } else if survey.rooms.isEmpty {
        ContentUnavailableView(
          "No room outline", systemImage: "square.dashed",
          description: Text("Check Photos or export the saved media."))
      } else {
        if tab == 0 {
          ZStack {
            Dollhouse(survey: survey) { part = $0 }
          }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(
            RoundedRectangle(cornerRadius: 18))
          Text("Drag to orbit  ·  Pinch to zoom  ·  Double-tap to reset").font(.caption)
            .foregroundStyle(Color.hint)
        } else {
          GeometryReader { proxy in
            let edge = min(proxy.size.width, proxy.size.height)
            let map = PlanMap(CGSize(width: edge, height: edge), survey.bounds)
            ZStack(alignment: .topLeading) {
              if let plan {
                Image(uiImage: plan).resizable().frame(width: edge, height: edge)
                  .onTapGesture { p in part = map.nearest(p, survey.parts) }
              }
              if showMarkers {
                ForEach(survey.shots) { s in
                  Button {
                    shot = s
                  } label: {
                    Image(systemName: "camera.circle.fill").symbolRenderingMode(.palette)
                      .foregroundStyle(.white, Color.ink).font(.system(size: 21)).frame(
                        width: 28, height: 28)
                  }
                  .accessibilityLabel("View photo " + s.id).position(map.pt(s.position))
                }
              }
            }.frame(width: edge, height: edge).clipShape(RoundedRectangle(cornerRadius: 20)).frame(
              maxWidth: .infinity, maxHeight: .infinity)
          }
          HStack {
            Text(survey.shots.isEmpty ? "Tap a wall or opening" : "Tap a wall, opening or camera")
              .font(.caption).foregroundStyle(Color.hint)
            Spacer()
            if !survey.shots.isEmpty { Toggle("Photos", isOn: $showMarkers).labelsHidden() }
          }
        }
        if !survey.sample && !survey.warnings.isEmpty {
          NavigationLink {
            List(survey.warnings, id: \.self) { Text($0) }.navigationTitle("Scan notes")
          } label: {
            HStack {
              Label(
                "Review \(survey.warnings.count) scan notes",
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
      Button {
        exporting = true
      } label: {
        ActionLabel(title: "Export", icon: "square.and.arrow.up")
      }
    }.padding(.horizontal, 18).padding(.bottom, 10)
      .background(Color.paper.ignoresSafeArea()).navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if !survey.sample {
          Menu {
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
      .task {
        let s = survey
        plan = await Task.detached { Draw.plan(s) }.value
        #if targetEnvironment(simulator)
          if ProcessInfo.processInfo.arguments.contains("-plan") { tab = 1 }
          if ProcessInfo.processInfo.arguments.contains("-export") { exporting = true }
        #endif
      }
      .sheet(item: $part) { p in PartSheet(p: p, s: survey) }
      .sheet(item: $shot) { p in PhotoPage(s: survey, shot: p) }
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
          ForEach(survey.shots) { s in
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
  var body: some View {
    NavigationStack {
      List {
        Section("Dimensions") {
          LabeledContent("Width", value: metres(p.width))
          LabeledContent("Height", value: metres(p.height))
          if p.depth > 0 { LabeledContent("Depth", value: metres(p.depth)) }
          LabeledContent("Source", value: s.sample ? "Sample" : "RoomPlan estimate")
          if !s.sample { LabeledContent("Detection confidence", value: p.confidence.capitalized) }
        }
        if !s.sample {
          let photos = s.shots.filter { $0.surfaces.contains(p.id) }
          Section("Related views") {
            if photos.isEmpty { Text("No matching views.").foregroundStyle(Color.hint) }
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
      PhotoPage(s: s, shot: item)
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
    }.task(id: shot.id) {
      let file = Files.dir(s).appendingPathComponent(shot.file)
      thumb = await Task.detached { Draw.thumbnail(file, size: 380) }.value
    }
  }
}
struct PhotoPage: View {
  let s: Survey
  let shot: Shot
  var body: some View {
    NavigationStack {
      VStack {
        if let image = UIImage(contentsOfFile: Files.dir(s).appendingPathComponent(shot.file).path)
        {
          Image(uiImage: image).resizable().scaledToFit()
        } else {
          Text("Photo unavailable")
        }
        Text("\(shot.room)  ·  \(shot.pixels[0]) × \(shot.pixels[1])  ·  \(Int(shot.time))s").font(
          .subheadline.monospacedDigit())
      }.navigationTitle(shot.id).navigationBarTitleDisplayMode(.inline)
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
            "One ZIP for a desktop agent. Includes all available photos, video, camera poses, depth maps and RoomPlan files."
          )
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
      .sheet(item: $share) { group in ShareFiles(urls: group.urls) }
      .onDisappear {
        if !busy && share == nil { for folder in folders { try? Files.fm.removeItem(at: folder) } }
      }
  }
  private func prepare(_ full: Bool) {
    busy = true
    error = nil
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(
      "survey-export-" + UUID().uuidString)
    folders.append(root)
    let s = survey
    Task {
      defer { busy = false }
      do {
        let urls = try await Task.detached(priority: .userInitiated) {
          try Export.prepare(s, full: full, root: root)
        }.value
        if full { share = ShareGroup(urls: urls) } else { files = urls }
      } catch { self.error = error.localizedDescription }
    }
  }
}
