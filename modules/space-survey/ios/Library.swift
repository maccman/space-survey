import SwiftUI
import UIKit

extension Color {
  static let ink = Color(uiColor: Ink.navy), coral = Color(uiColor: Ink.accent),
    paper = Color(uiColor: Ink.pale)
  static let hint = Color(uiColor: UIColor(hex: 0x586D80)),
    peach = Color(uiColor: UIColor(hex: 0xFFEBDF))
}
struct ActionLabel: View {
  let title: String, icon: String
  var body: some View {
    Label(title, systemImage: icon).font(.headline).foregroundStyle(.white)
      .frame(maxWidth: .infinity).frame(minHeight: 57).background(
        Color.ink, in: RoundedRectangle(cornerRadius: 18)
      )
      .contentShape(Rectangle())
  }
}
struct Blueprint: View {
  var body: some View {
    Canvas { ctx, s in
      var p = Path()
      for x in stride(from: CGFloat(0), through: s.width, by: 22) {
        for y in stride(from: CGFloat(0), through: s.height, by: 22) {
          p.addEllipse(in: CGRect(x: x, y: y, width: 1.7, height: 1.7))
        }
      }
      ctx.fill(p, with: .color(.ink.opacity(0.13)))
    }.accessibilityHidden(true)
  }
}
struct Illustration: View {
  let survey: Survey
  @State private var image: UIImage?
  var body: some View {
    ZStack {
      if let image {
        Image(uiImage: image).resizable().scaledToFit().accessibilityLabel(
          "Dollhouse of " + survey.name)
      }
    }.task(id: survey.id) {
      let s = survey
      image = await Task.detached(priority: .userInitiated) { Draw.doll(s, width: 1000) }.value
    }
  }
}

struct LibraryView: View {
  @State private var spaces: [Survey] = []
  @State private var scanning = false
  @State private var showHelp = false
  @State private var path: [String] = []
  @State private var toDelete: Survey?
  @State private var error: String?
  @State private var latest: String?
  var body: some View {
    NavigationStack(path: $path) {
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          HStack {
            Text("Space Survey").font(.largeTitle.bold()).tracking(-1.2)
            Spacer()
            Button {
              showHelp = true
            } label: {
              Image(systemName: "questionmark.circle").font(.title2).frame(width: 44, height: 44)
            }.accessibilityLabel("Scanning tips")
          }
          if spaces.isEmpty {
            Button {
              path.append("sample")
            } label: {
              VStack(spacing: 0) {
                HStack {
                  Label("Sample space", systemImage: "square.3.layers.3d").font(
                    .subheadline.weight(.semibold))
                  Spacer()
                  Image(systemName: "arrow.up.right").font(.subheadline.bold())
                }.padding(20)
                Illustration(survey: .example).aspectRatio(1.35, contentMode: .fit).padding(
                  .horizontal, 4)
                HStack(alignment: .center) {
                  VStack(alignment: .leading, spacing: 4) {
                    Text("Studio & study").font(.headline)
                    Text("2 rooms  ·  48 m²").font(.subheadline).foregroundStyle(Color.hint)
                  }
                  Spacer()
                  Text("Explore").font(.subheadline.bold()).padding(.horizontal, 15).padding(
                    .vertical, 9
                  ).background(Color.peach, in: Capsule())
                }.padding(20)
              }.background(Blueprint()).background(.white).clipShape(
                RoundedRectangle(cornerRadius: 26))
            }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 9) {
              Text("Scan your first space").font(.title2.bold()).tracking(-0.6)
              Text(
                "Scan the whole floor in one walk. Move through doorways and tap Finish at the end."
              ).font(.body).foregroundStyle(Color.hint).lineSpacing(3)
            }.padding(.horizontal, 3)
          } else {
            Text("\(spaces.count) saved " + (spaces.count == 1 ? "space" : "spaces")).font(
              .subheadline.weight(.medium)
            ).foregroundStyle(Color.hint)
            LazyVStack(spacing: 14) {
              ForEach(spaces) { s in
                Button {
                  path.append(s.id)
                } label: {
                  HStack(spacing: 12) {
                    Illustration(survey: s).frame(width: 106, height: 101).background(
                      Color.paper, in: RoundedRectangle(cornerRadius: 15))
                    VStack(alignment: .leading, spacing: 7) {
                      Text(s.name).font(.headline).lineLimit(2)
                      Text(summary(s)).font(.subheadline).foregroundStyle(Color.hint)
                      Text(
                        s.status == "Saved"
                          ? s.date.formatted(date: .abbreviated, time: .shortened)
                          : "Review incomplete scan"
                      ).font(.caption).foregroundStyle(
                        s.status == "Saved" ? Color.hint : Color.orange)
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(
                      Color.hint)
                  }.padding(13).background(.white, in: RoundedRectangle(cornerRadius: 22))
                }.buttonStyle(.plain).contextMenu {
                  Button("Delete", systemImage: "trash", role: .destructive) { toDelete = s }
                }
              }
            }
            Button("Explore sample space") { path.append("sample") }.font(
              .subheadline.weight(.semibold))
          }
        }.padding(.horizontal, 20).padding(.vertical, 14)
      }
      .background(Color.paper.ignoresSafeArea())
      .safeAreaInset(edge: .bottom) {
        Button {
          scanning = true
        } label: {
          ActionLabel(title: "Start Scan", icon: "viewfinder")
        }.padding(.horizontal, 20).padding(.vertical, 12).background(Color.paper)
      }
      .navigationDestination(for: String.self) { key in
        if let item = key == "sample" ? Survey.example : spaces.first(where: { $0.id == key }) {
          Review(
            survey: item,
            rename: { edited in
              do {
                try Files.save(edited)
                if edited.status != "Recording", edited.analysis != nil {
                  Recovery.clearAfterSave(edited)
                }
                if let i = spaces.firstIndex(where: { $0.id == edited.id }) { spaces[i] = edited }
              } catch { self.error = error.localizedDescription }
            }, delete: { toDelete = item })
        }
      }
      .toolbar(.hidden, for: .navigationBar)
    }.foregroundStyle(Color.ink).tint(.ink).preferredColorScheme(.light)
      .onAppear {
        spaces = Files.list()
        #if targetEnvironment(simulator)
          if ProcessInfo.processInfo.arguments.contains("-sample") { path = ["sample"] }
          if ProcessInfo.processInfo.arguments.contains("-scanner") { scanning = true }
        #endif
      }
      .sheet(isPresented: $showHelp) { Guide() }
      .fullScreenCover(
        isPresented: $scanning,
        onDismiss: {
          spaces = Files.list()
          if let latest, spaces.contains(where: { $0.id == latest }) { path = [latest] }
          latest = nil
        }
      ) {
        ScanScreen { survey in
          latest = survey?.id
          scanning = false
        }.interactiveDismissDisabled()
      }
      .confirmationDialog(
        "Delete this scan and its original media?",
        isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
        titleVisibility: .visible
      ) {
        if let target = toDelete {
          Button("Delete space", role: .destructive) {
            do {
              try Files.fm.removeItem(at: Files.dir(target))
              path = []
              spaces = Files.list()
            } catch { self.error = error.localizedDescription }
          }
        }
      }
      .alert(
        "Couldn’t update survey",
        isPresented: Binding(get: { error != nil }, set: { _ in error = nil })
      ) {
        Button("OK") {}
      } message: {
        Text(error ?? "")
      }
  }
}
func summary(_ s: Survey) -> String {
  let count = s.areas.isEmpty ? s.rooms.count : s.areas.count
  let kind = s.areas.isEmpty ? "room" : "area"
  return "\(count) " + kind + (count == 1 ? "" : "s") + "  ·  "
    + (s.area > 0 ? String(format: "%.1f m²", s.area) : "Area pending")
}
struct Guide: View {
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      List {
        Section("Before scanning") {
          Label(
            "Use a LiDAR iPhone. Turn on the lights and open connecting doors.",
            systemImage: "lightbulb")
          Label(
            "Allow space for photos and silent video. Avoid mirrors and direct glare.",
            systemImage: "camera")
        }
        Section("One continuous walk") {
          Label(
            "Walk slowly around the perimeter. Include corners, windows, doorways and the ceiling.",
            systemImage: "viewfinder")
          Label(
            "Walk through doors without tapping. Revisit orange edges and finish near your starting corner. For separate RoomPlan scans, use Next Room in the capture menu.",
            systemImage: "door.left.hand.open")
          Label(
            "Stay on one floor. Review suggested areas and check measurements before relying on them.",
            systemImage: "ruler")
        }
        Section("On this iPhone") {
          Text(
            "Scans stay in the app until shared. Deleting the app removes its surveys. Export a full ZIP to keep a copy."
          )
          Text("Check photos and footage for private details before sharing them.")
        }
      }.navigationTitle("Scanning tips").toolbar { Button("Done") { dismiss() } }
    }.tint(.ink)
  }
}
