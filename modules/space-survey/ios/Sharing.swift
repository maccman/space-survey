import AVFoundation
import AVKit
import CryptoKit
import SwiftUI

struct Approval {
  // Absence is exclusion. An empty mask list is explicit approval of the whole still.
  var masks = [String: [CGRect]]()
  var video: [ClosedRange<Double>] = []
  func render(_ image: UIImage, id: String) throws -> UIImage {
    guard let rects = masks[id] else { throw MediaError("Review photo " + id + " first.") }
    let f = UIGraphicsImageRendererFormat()
    f.scale = 1
    f.opaque = true
    return UIGraphicsImageRenderer(size: image.size, format: f).image { c in
      image.draw(in: CGRect(origin: .zero, size: image.size))
      UIColor.black.setFill()
      for r in rects {
        let box = r.applying(CGAffineTransform(scaleX: image.size.width, y: image.size.height))
        c.fill(box.integral.insetBy(dx: -3, dy: -3))
      }
    }
  }
}
enum Integrity {
  struct Record: Encodable {
    var file: String
    var bytes: Int
    var sha256: String
  }
  static func manifest(_ files: [(String, URL)]) throws -> Data {
    var records = [Record]()
    for (path, url) in files {
      let file = try FileHandle(forReadingFrom: url)
      defer { try? file.close() }
      var hash = SHA256()
      var count = 0
      while let block = try file.read(upToCount: 1024 * 1024), !block.isEmpty {
        try Task.checkCancellation()
        count += block.count
        hash.update(data: block)
      }
      records.append(
        Record(
          file: path, bytes: count,
          sha256: hash.finalize().map { String(format: "%02x", $0) }.joined()))
    }
    return try Files.json(records)
  }
}

enum ReviewedVideo {
  // Decode and re-encode. No compressed data, metadata or audio from the original is copied.
  static func write(_ source: URL, to target: URL, ranges: [ClosedRange<Double>]) async throws {
    guard !ranges.isEmpty else { throw MediaError("Select a video interval first.") }
    let asset = AVURLAsset(url: source)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else {
      throw MediaError("Cannot read the original video.")
    }
    let size = try await track.load(.naturalSize)
    let transform = try await track.load(.preferredTransform)
    let width = Int(size.width)
    let height = Int(size.height)
    let reader = try AVAssetReader(asset: asset)
    let attrs: [String: Any] = [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
    ]
    let decoded = AVAssetReaderTrackOutput(track: track, outputSettings: attrs)
    guard reader.canAdd(decoded) else { throw MediaError("Video decoding unavailable.") }
    reader.add(decoded)
    let writer = try AVAssetWriter(url: target, fileType: .mov)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: width, AVVideoHeightKey: height,
      ])
    input.transform = transform
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input, sourcePixelBufferAttributes: attrs)
    var buf: CVPixelBuffer?
    guard
      CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &buf)
        == kCVReturnSuccess,
      let black = buf, writer.canAdd(input)
    else { throw MediaError("Cannot mask the video.") }
    CVPixelBufferLockBaseAddress(black, [])
    memset(CVPixelBufferGetBaseAddress(black)!, 0, CVPixelBufferGetDataSize(black))
    CVPixelBufferUnlockBaseAddress(black, [])
    writer.add(input)
    guard writer.startWriting(), reader.startReading() else {
      throw MediaError("Cannot process this video.")
    }
    writer.startSession(atSourceTime: .zero)
    var frames = 0
    while let sample = decoded.copyNextSampleBuffer() {
      let pts = sample.presentationTimeStamp
      let approved = ranges.contains { $0.contains(pts.seconds) }
      guard let buffer = sample.imageBuffer else {
        throw MediaError("A video frame could not be read.")
      }
      var waited = 0
      while !input.isReadyForMoreMediaData {
        guard writer.status == .writing, waited < 3000 else {
          throw MediaError("Export stalled. Try again without video.")
        }
        try await Task.sleep(for: .milliseconds(5))
        waited += 1
      }
      guard adaptor.append(approved ? buffer : black, withPresentationTime: pts) else {
        throw MediaError("Could not write the masked video.")
      }
      frames += 1
    }
    guard reader.status == .completed, frames > 0 else {
      throw MediaError("Video read incomplete.")
    }
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw MediaError("Video redaction failed.") }
  }
}

struct SelectionReview: View {
  let survey: Survey
  let privateCopy: Bool
  @Binding var approval: Approval
  @Binding var chosen: Set<String>
  @State private var selected: Shot?
  @State private var filter = true
  @State private var recommended = Set<String>()
  @Environment(\.dismiss) var dismiss
  var body: some View {
    NavigationStack {
      List {
        Section {
          Text(
            privateCopy
              ? "Only approved photographs are included. Open each image and cover sensitive details. All other photos and video frames stay out of the copy."
              : "Pick the views to share. Each area gets a starting selection. Full archives keep every original."
          ).font(.subheadline)
          if privateCopy
            && Files.fm.fileExists(
              atPath: Files.dir(survey).appendingPathComponent("walkthrough.mov").path)
          {
            NavigationLink {
              VideoApproval(
                source: Files.dir(survey).appendingPathComponent("walkthrough.mov"),
                approval: $approval)
            } label: {
              Label(
                approval.video.isEmpty
                  ? "Video excluded" : "\(approval.video.count) video intervals approved",
                systemImage: "video")
            }
          }
          Picker("Show", selection: $filter) {
            Text("Suggested").tag(true)
            Text("All photos").tag(false)
          }.pickerStyle(.segmented)
        }
        let groups = Dictionary(grouping: survey.shots) { $0.areaID ?? $0.room }
        ForEach(groups.keys.sorted(), id: \.self) { key in
          let all = groups[key] ?? []
          let images = filter ? all.filter { recommended.contains($0.id) } : all
          if !images.isEmpty {
            Section(survey.areas.first { $0.id == key }?.name ?? key) {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 8)], spacing: 9) {
                ForEach(images) { shot in
                  let approved =
                    privateCopy ? approval.masks[shot.id] != nil : chosen.contains(shot.id)
                  Button {
                    if privateCopy {
                      selected = shot
                    } else if approved {
                      chosen.remove(shot.id)
                    } else {
                      chosen.insert(shot.id)
                    }
                  } label: {
                    VStack(spacing: 4) {
                      Thumbnail(s: survey, shot: shot).frame(height: 114).overlay(
                        alignment: .topTrailing
                      ) {
                        Image(systemName: approved ? "checkmark.circle.fill" : "circle")
                          .symbolRenderingMode(.palette).foregroundStyle(.white, Color.ink).padding(
                            6
                          )
                          .background(.black.opacity(0.30), in: Circle())
                      }
                      Text(shot.id).font(.caption.monospaced())
                    }
                  }.buttonStyle(.plain)
                }
              }
            }
          }
        }
      }.navigationTitle(privateCopy ? "Review private copy" : "Choose photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .bottomBar) {
            Text("\(privateCopy ? approval.masks.count:chosen.count) photos selected").font(
              .subheadline)
          }
          ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .onAppear { recommended = Set(survey.recommended.map(\.id)) }
        .sheet(item: $selected) { shot in MaskPhoto(survey: survey, shot: shot, approval: $approval)
        }
    }.tint(.ink)
  }
}

struct MaskPhoto: View {
  let survey: Survey, shot: Shot
  @Binding var approval: Approval
  @State private var rects = [CGRect]()
  @State private var active: CGRect?
  @State private var image: UIImage?
  @Environment(\.dismiss) private var dismiss
  var body: some View {
    NavigationStack {
      VStack(spacing: 12) {
        Text("Drag over faces, screens or other private details to cover them.").font(.subheadline)
        if let image {
          Image(uiImage: image).resizable().scaledToFit().overlay {
            GeometryReader { g in
              ZStack(alignment: .topLeading) {
                Color.clear
                let list = rects + (active.map { [$0] } ?? [])
                ForEach(list.indices, id: \.self) { i in
                  let b = list[i].applying(
                    CGAffineTransform(scaleX: g.size.width, y: g.size.height))
                  Rectangle().fill(.black).frame(width: b.width, height: b.height).offset(
                    x: b.minX, y: b.minY)
                }
              }.contentShape(Rectangle()).gesture(
                DragGesture(minimumDistance: 2).onChanged { v in
                  let r = CGRect(
                    x: v.startLocation.x, y: v.startLocation.y, width: v.translation.width,
                    height: v.translation.height
                  ).standardized
                  active = r.applying(
                    CGAffineTransform(scaleX: 1 / g.size.width, y: 1 / g.size.height)
                  ).intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
                }.onEnded { _ in
                  if let r = active, !r.isEmpty { rects.append(r) }
                  active = nil
                })
            }
          }
        }
        HStack {
          Button("Undo") { _ = rects.popLast() }.disabled(rects.isEmpty)
          Spacer()
          Button("Exclude", role: .destructive) {
            approval.masks[shot.id] = nil
            dismiss()
          }
        }.padding(.vertical, 4)
        Button {
          approval.masks[shot.id] = rects
          dismiss()
        } label: {
          ActionLabel(title: "Approve photo", icon: "checkmark")
        }.disabled(image == nil)
      }.padding().navigationTitle(shot.id).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Cancel") { dismiss() } }
        .onAppear {
          rects = approval.masks[shot.id] ?? []
        }
        .task(id: shot.id) {
          image = await Task.detached { VideoFrames.image(shot, at: Files.dir(survey), size: 1536) }
            .value
        }
    }
  }
}

struct VideoApproval: View {
  let source: URL
  @Binding var approval: Approval
  @State private var player: AVPlayer?
  @State private var start: Double = 0
  @State private var end: Double = 0
  func label(_ time: Double) -> String { String(format: "%.1f s", time) }
  var body: some View {
    List {
      VideoPlayer(player: player).frame(height: 290)
      Section {
        Button("Set start · " + label(start)) {
          player?.pause()
          start = player?.currentTime().seconds ?? 0
        }
        Button("Set end · " + label(end)) {
          player?.pause()
          end = player?.currentTime().seconds ?? 0
        }
        Button("Approve visible interval") {
          approval.video.append(start...end)
          start = 0
          end = 0
        }.disabled(!(start >= 0 && end > start && end.isFinite))
      } footer: {
        Text(
          "Review the full interval before approving. All frames inside it are visible, including any faces or screens. Other frames are black. Remove all intervals to exclude video."
        )
      }
      Section("Approved intervals") {
        ForEach(approval.video.indices, id: \.self) { i in
          let r = approval.video[i]
          Button(
            label(r.lowerBound) + " – " + label(r.upperBound) + " · Remove", role: .destructive
          ) { approval.video.remove(at: i) }
        }
      }
    }.onAppear { player = AVPlayer(url: source) }.onDisappear {
      player?.pause()
      player = nil
    }
    .navigationTitle("Review video").navigationBarTitleDisplayMode(.inline)
  }
}
