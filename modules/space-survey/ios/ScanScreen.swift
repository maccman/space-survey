import RoomPlan
import SwiftUI

struct CameraSurface: UIViewRepresentable {
  let view: RoomCaptureView
  func makeUIView(context: Context) -> RoomCaptureView { view }
  func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

struct MiniMap: View {
  @ObservedObject var scan: Scanner
  var body: some View {
    Canvas { ctx, size in
      var rooms = scan.survey.rooms
      if let live = scan.live { rooms.append(live) }
      let map = PlanMap(
        size, Bounds(rooms.flatMap { [$0.bounds.low, $0.bounds.high] } + [scan.camera]),
        margin: 0.15)
      for room in rooms {
        for p in room.parts where p.aperture || p.kind == "wall" {
          var line = Path()
          line.move(to: map.pt(p.start))
          line.addLine(to: map.pt(p.end))
          let seen = room.id != scan.live?.id || scan.coverage.contains(p.id)
          ctx.stroke(line, with: .color(seen ? .white : .coral), lineWidth: p.aperture ? 5 : 2.5)
        }
      }
      let c = map.pt(scan.camera)
      var wedge = Path()
      wedge.move(to: c)
      let angle = atan2(-scan.direction.y, scan.direction.x)
      wedge.addArc(
        center: c, radius: 25, startAngle: .radians(Double(angle) - 0.55),
        endAngle: .radians(Double(angle) + 0.55), clockwise: false)
      wedge.closeSubpath()
      ctx.fill(wedge, with: .color(.cyan.opacity(0.5)))
      ctx.fill(
        Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(.cyan))
    }.frame(width: 136, height: 122).background(
      .black.opacity(0.62), in: RoundedRectangle(cornerRadius: 17)
    )
    .accessibilityLabel("\(scan.missed) surfaces need another view")
  }
}

struct ScanScreen: View {
  @StateObject private var scan = Scanner()
  @Environment(\.scenePhase) private var phase
  @State private var confirm = false
  @State private var pendingEnd = true
  let close: (Survey?) -> Void
  var body: some View {
    ZStack {
      Color.ink.ignoresSafeArea()
      if let view = scan.preview { CameraSurface(view: view).ignoresSafeArea() }
      if scan.stage == .blocked {
        VStack(spacing: 22) {
          Image(systemName: "viewfinder").font(.system(size: 51)).foregroundStyle(Color.coral)
          Text("Scan unavailable").font(.title.bold())
          Text(scan.problem ?? "").multilineTextAlignment(.center)
          if scan.denied {
            Button("Open Settings") {
              UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
            }.buttonStyle(.bordered)
          }
          Button("Back to spaces") { close(nil) }.buttonStyle(.borderedProminent).tint(.white)
            .foregroundStyle(Color.ink)
        }.padding(28)
      } else if [.scanning, .between].contains(scan.stage) {
        VStack(spacing: 12) {
          HStack {
            HStack(spacing: 8) {
              Circle().fill(Color.coral).frame(width: 9, height: 9)
              Text(String(format: "%02d:%02d", scan.elapsed / 60, scan.elapsed % 60))
                .monospacedDigit()
              Divider().frame(height: 14).background(.white)
              Label("\(scan.survey.shots.count)", systemImage: "camera.fill").monospacedDigit()
            }.padding(.horizontal, 16).frame(height: 44).background(
              .black.opacity(0.68), in: Capsule())
            Spacer()
            Button("Finish") { stop(true) }.padding(.horizontal, 18).frame(height: 44).background(
              .white, in: Capsule()
            ).foregroundStyle(Color.ink)
          }.font(.headline)
          Spacer()
          HStack(alignment: .bottom) {
            MiniMap(scan: scan)
            Spacer()
            Text(scan.stage == .between ? "Room saved" : scan.locationLabel).font(
              .headline
            ).padding(12).background(.black.opacity(0.68), in: Capsule())
          }
          Text(scan.hint).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
            .padding(15).frame(maxWidth: .infinity).background(
              .black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18))
          if scan.stage == .between {
            Button {
              scan.beginRoom()
            } label: {
              ActionLabel(title: "Start Next Room", icon: "door.left.hand.open")
            }
          } else {
            HStack {
              Label(
                "Walk through doors freely",
                systemImage: "point.bottomleft.forward.to.point.topright.scurvepath"
              ).font(.footnote.weight(.semibold))
              Spacer()
              Menu {
                Button("Next Room · manual split", systemImage: "door.left.hand.open") {
                  stop(false)
                }
              } label: {
                Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
              }.accessibilityLabel("More capture options")
            }.padding(.leading, 14).background(.black.opacity(0.66), in: Capsule())
          }
        }.padding(18)
      } else {
        VStack(spacing: 16) {
          ProgressView().tint(.white)
          Text(scan.stage == .ready ? "Preparing camera…" : scan.finishing)
        }.padding(28).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 20))
      }
    }.foregroundStyle(.white).tint(.white)
      .task { await scan.start() }
      .onChange(of: scan.stage) { _, stage in if stage == .finished { close(scan.survey) } }
      .onChange(of: phase) { _, new in
        if new == .background { scan.interrupt("The scan was interrupted. Check the last room.") }
      }
      .confirmationDialog(
        "Some surfaces may need another pass", isPresented: $confirm, titleVisibility: .visible
      ) {
        Button(pendingEnd ? "Finish anyway" : "Save and continue") {
          scan.stopRoom(end: pendingEnd)
        }
        Button("Keep scanning", role: .cancel) {}
      } message: {
        Text(
          "Review orange edges or tilt up for a ceiling view. You can still finish and inspect the results."
        )
      }
  }
  private func stop(_ end: Bool) {
    if scan.stage == .between {
      Task { await scan.finish() }
      return
    }
    if scan.missed > 0 || !scan.hasCeiling || scan.live == nil || !scan.tracking {
      pendingEnd = end
      confirm = true
    } else {
      scan.stopRoom(end: end)
    }
  }
}
