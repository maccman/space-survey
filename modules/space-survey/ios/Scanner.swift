import ARKit
import AVFoundation
import Combine
import RoomPlan
import SwiftUI

@MainActor
final class Scanner: NSObject, ObservableObject, RoomCaptureSessionDelegate, RoomCaptureViewDelegate
{
  override init() { super.init() }
  nonisolated required init?(coder: NSCoder) { return nil }
  nonisolated func encode(with coder: NSCoder) {}
  enum Stage: Equatable { case ready, scanning, saving, between, finalizing, finished, blocked }
  @Published var stage = Stage.ready
  @Published var note = "Point at a wall to begin"
  @Published var live: Room?
  @Published var survey = Survey(name: Date.now.formatted(.dateTime.month().day().hour().minute()))
  @Published var camera = P.zero
  @Published var direction = P.zero
  @Published var coverage = Set<String>()
  @Published var elapsed = 0
  @Published var tracking = true
  @Published var warning: String?
  @Published var problem: String?
  @Published var hasCeiling = false
  @Published var denied = false
  private let ar = ARSession()
  private var view: RoomCaptureView?
  private var link: CADisplayLink?
  private var movie: Walkthrough?
  private var started: Double?
  private var raw: [CapturedRoom] = []
  private var captureTask: Task<Void, Never>?
  private var lastCheck: Double = -1, lastTime: Double = -1, lastPhoto: Double = -1
  private var lastTracking: Double = 0
  private var lastDelivery: Double = 0
  private var nextFrame = 0, captureCount = 0
  private var useHighRes = false
  private var highResPending = false
  private var roomClosing = false
  private var saved = false
  private var closing = false
  private var background: UIBackgroundTaskIdentifier = .invalid
  private var frameID: String { "R\(raw.count+1)" }
  private var dir: URL { Files.dir(survey) }
  var preview: RoomCaptureView? { view }
  private var watchdog: Task<Void, Never>?
  private var roomShots: [Shot] { survey.shots.filter { $0.room == frameID } }
  var missed: Int {
    live?.parts.filter { ($0.kind == "wall" || $0.aperture) && !coverage.contains($0.id) }.count
      ?? 0
  }
  var hint: String {
    if !tracking { return "Slow down and revisit a familiar corner" }
    if let warning { return warning }
    if stage == .between { return "Walk through the doorway, then start the next room" }
    if !note.isEmpty { return note }
    if let live, live.walls.count >= 3 {
      if live.parts.contains(where: { $0.aperture && !coverage.contains($0.id) }) {
        return "Face the doorway or window marked in orange"
      }
      if missed > 0 { return "Turn toward the orange walls on the map" }
      if !hasCeiling { return "Tilt up for a view of the ceiling" }
      if live.parts.contains(where: { $0.confidence == "low" }) {
        return "Make another slow pass along uncertain edges"
      }
      return "Check all corners before finishing this room"
    }
    return "Sweep slowly across walls and corners"
  }

  func start() async {
    guard stage == .ready else { return }
    guard RoomCaptureSession.isSupported,
      ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    else {
      block(
        "Scanning requires an iPhone with LiDAR. You can explore the sample space and review saved surveys on this device."
      )
      return
    }
    guard await AVCaptureDevice.requestAccess(for: .video) else {
      denied = true
      block("Camera access is off. Allow camera access in Settings to scan a space.")
      return
    }
    guard !Task.isCancelled, stage == .ready else { return }
    guard Files.available(Files.base.deletingLastPathComponent()) > 750_000_000 else {
      block("Free at least 750 MB before starting a scan.")
      return
    }
    do {
      try Files.save(survey)
      for sub in ["photos", "depth", "roomplan"] {
        try Files.fm.createDirectory(
          at: dir.appendingPathComponent(sub), withIntermediateDirectories: true)
      }
    } catch {
      block(error.localizedDescription)
      return
    }
    saved = true
    let config = ARWorldTrackingConfiguration()
    config.frameSemantics = .sceneDepth
    if ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh) {
      config.sceneReconstruction = .mesh
    }
    if let format = ARWorldTrackingConfiguration
      .recommendedVideoFormatForHighResolutionFrameCapturing
    {
      config.videoFormat = format
      useHighRes = true
    }
    config.providesAudioData = false
    ar.run(config)
    let v = RoomCaptureView(frame: .zero, arSession: ar)
    v.delegate = self
    v.captureSession.delegate = self
    v.isModelEnabled = false
    view = v
    movie = Walkthrough(dir) { [weak self] s in Task { @MainActor in self?.addIssue(s) } }
    UIApplication.shared.isIdleTimerDisabled = true
    lastDelivery = CACurrentMediaTime()
    let clock = CADisplayLink(target: self, selector: #selector(tick))
    clock.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
    clock.add(to: .main, forMode: .common)
    link = clock
    beginRoom()
  }
  private func block(_ text: String) {
    problem = text
    stage = .blocked
  }
  private func addIssue(_ text: String) {
    if !survey.issues.contains(text) { survey.issues.append(text) }
    warning = text
  }
  func beginRoom() {
    guard stage == .ready || stage == .between else { return }
    processing = false
    live = nil
    coverage = []
    note = ""
    hasCeiling = false
    lastPhoto = -1
    stage = .scanning
    var config = RoomCaptureSession.Configuration()
    config.isCoachingEnabled = true
    view?.captureSession.run(configuration: config)
  }
  @objc private func tick() {
    guard !closing else { return }
    guard let frame = ar.currentFrame, frame.timestamp > lastTime else {
      if CACurrentMediaTime() - lastDelivery > 12 && [.scanning, .between].contains(stage) {
        interrupt("Camera stream interrupted. Check the saved rooms.")
      }
      return
    }
    lastDelivery = CACurrentMediaTime()
    let t = frame.timestamp
    lastTime = t
    if started == nil {
      started = t
      lastTracking = t
    }
    guard let started else { return }
    let meta = FrameInfo(frame, stage == .scanning ? frameID : "transition", started)
    movie?.append(frame.capturedImage, meta)
    if meta.tracking { lastTracking = t }
    if Int(meta.time) != elapsed {
      elapsed = Int(meta.time)
      let heat = ProcessInfo.processInfo.thermalState
      if heat == .critical || Files.available(dir) < 240_000_000 {
        interrupt(
          heat == .critical
            ? "The phone needs to cool down." : "Low storage. Clear space before scanning again.")
        return
      }
      if t - lastTracking > 12 {
        interrupt("Tracking was lost. Check the alignment of the saved rooms.")
        return
      }
      if heat == .serious {
        useHighRes = false
        warning = "Phone getting warm. Finish this room soon."
      }
    }
    guard t - lastCheck > 0.14 else { return }
    lastCheck = t
    tracking = meta.tracking
    let position = surveyPoint(xyz(frame.camera.transform.columns.3))
    let forward = -surveyPoint(xyz(frame.camera.transform.columns.2))
    let turn = length(forward - direction)
    let move = length(position - camera)
    camera = position
    direction = forward
    guard stage == .scanning, meta.tracking, captureTask == nil, !highResPending,
      t - lastPhoto > 0.8, turn < 0.19, move < 0.20
    else { return }
    let current = roomShots
    let recent = current.last
    let isNew =
      recent == nil || length(recent!.position - position) > 0.5
      || dot(recent!.direction, forward) < 0.945
    guard isNew || t - lastPhoto > 4 else { return }
    if current.contains(where: {
      length($0.position - position) < 0.32 && dot($0.direction, forward) > 0.974
    }) {
      return
    }
    guard Photography.quality(frame.capturedImage) > 0.08 else { return }
    lastPhoto = t
    if useHighRes && captureCount % 3 == 1 && turn < 0.07 && move < 0.1 {
      highResPending = true
      let room = frameID
      ar.captureHighResolutionFrame { [weak self] high, _ in
        DispatchQueue.main.async {
          guard let self else { return }
          self.highResPending = false
          guard self.stage == .scanning, self.frameID == room else { return }
          if let high {
            self.capture(high)
          } else {
            self.useHighRes = false
            self.lastPhoto = -1
          }
        }
      }
    } else {
      capture(frame)
    }
  }
  private func capture(_ frame: ARFrame) {
    guard let started else { return }
    nextFrame += 1
    captureCount += 1
    let id = String(format: "P%05d", nextFrame)
    let room = frameID
    let folder = dir
    captureTask = Task {
      defer { captureTask = nil }
      do {
        let shot = try await Task.detached(priority: .userInitiated) {
          try autoreleasepool {
            try Photography.save(frame, room: room, id: id, origin: started, dir: folder)
          }
        }.value
        survey.shots.append(shot)
        if shot.direction.z > 0.35 { hasCeiling = true }
        if let live { updateCoverage(live) }
        if survey.shots.count % 4 == 1 { try Files.save(survey) }
      } catch {
        if !error.localizedDescription.contains("steady") { addIssue(error.localizedDescription) }
      }
    }
  }
  private func updateCoverage(_ model: Room) {
    let shots = roomShots
    let walls = model.walls
    coverage = Set(
      model.parts.filter { part in
        (part.kind == "wall" || part.aperture)
          && shots.contains(where: { $0.sees(part, among: walls) })
      }.map(\.id))
  }
  private var lastModel: TimeInterval = -1
  nonisolated func captureSession(_ session: RoomCaptureSession, didUpdate room: CapturedRoom) {
    Task { @MainActor in self.update(room) }
  }
  private func update(_ room: CapturedRoom) {
    guard stage == .scanning, lastTime - lastModel > 0.35 else { return }
    lastModel = lastTime
    let model = Room(room, id: frameID, name: "Room \(raw.count+1)")
    live = model
    updateCoverage(model)
  }
  nonisolated func captureSession(
    _ session: RoomCaptureSession, didProvide instruction: RoomCaptureSession.Instruction
  ) {
    Task { @MainActor in self.coach(instruction) }
  }
  private func coach(_ instruction: RoomCaptureSession.Instruction) {
    switch instruction {
    case .moveAwayFromWall: note = "Step back from the wall"
    case .moveCloseToWall: note = "Move closer to the wall"
    case .slowDown: note = "Move the phone more slowly"
    case .turnOnLight: note = "Add light to this room"
    case .lowTexture: note = "Aim toward a corner or doorway"
    default: note = ""
    }
  }
  nonisolated func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?)
    -> Bool
  {
    Task { @MainActor in self.process(roomDataForProcessing, error) }
    return false
  }
  nonisolated func captureView(didPresent processedResult: CapturedRoom, error: Error?) {}
  func stopRoom(end: Bool) {
    guard stage == .scanning else { return }
    stage = .saving
    roomClosing = end
    view?.captureSession.stop(pauseARSession: false)
    watchdog = Task {
      try? await Task.sleep(for: .seconds(15))
      if !Task.isCancelled && stage == .saving {
        addIssue("Room processing timed out. Saved the available evidence.")
        await finish()
      }
    }
  }
  private var processing = false
  nonisolated func captureSession(
    _ session: RoomCaptureSession, didEndWith data: CapturedRoomData, error: Error?
  ) {
    Task { @MainActor in self.process(data, error) }
  }
  private func process(_ data: CapturedRoomData, _ error: Error?) {
    guard !processing else { return }
    guard stage == .scanning || stage == .saving else { return }
    processing = true
    if stage == .scanning { roomClosing = true }
    stage = .saving
    watchdog?.cancel()
    Task {
      await captureTask?.value
      do {
        if let error { throw error }
        let r = try await RoomBuilder(options: []).capturedRoom(from: data)
        let id = frameID
        let entry = Room(r, id: id, name: "Room \(raw.count+1)")
        guard !entry.walls.isEmpty else {
          throw MediaError("No walls found. Scan more slowly in good light.")
        }
        raw.append(r)
        survey.rooms.append(entry)
        survey.associate()
        try Files.save(survey)
        let url = dir.appendingPathComponent("roomplan/" + id + ".json")
        try Files.json(r).write(to: url, options: .atomic)
        if roomClosing {
          await finish()
        } else {
          stage = .between
          note = ""
        }
      } catch {
        addIssue("Room incomplete. " + error.localizedDescription)
        await finish()
      }
    }
  }
  func interrupt(_ reason: String) {
    guard saved, !closing, stage != .finished else { return }
    if background == .invalid {
      background = UIApplication.shared.beginBackgroundTask(withName: "Save survey")
    }
    addIssue(reason)
    if stage == .scanning {
      stopRoom(end: true)
    } else if stage == .saving {
      roomClosing = true
    } else {
      Task { await finish() }
    }
  }
  func finish() async {
    guard !closing else { return }
    closing = true
    stage = .finalizing
    link?.invalidate()
    link = nil
    UIApplication.shared.isIdleTimerDisabled = false
    let mesh = ar.currentFrame?.anchors.compactMap { $0 as? ARMeshAnchor } ?? []
    ar.pause()
    await captureTask?.value
    await movie?.finish()
    movie = nil
    view = nil
    let folder = dir
    do {
      try await Task.detached(priority: .utility) {
        try MeshCapture.write(mesh, to: folder.appendingPathComponent("mesh.ply"))
      }.value
    } catch {
      addIssue("Mesh unavailable. " + error.localizedDescription)
      try? Files.fm.removeItem(at: folder.appendingPathComponent("mesh.ply"))
    }
    if raw.count > 1 {
      do {
        let structure = try await StructureBuilder(options: []).capturedStructure(from: raw)
        guard structure.rooms.count == raw.count else {
          throw MediaError("Missing rooms after merging.")
        }
        try Files.json(structure).write(
          to: folder.appendingPathComponent("roomplan/structure.json"), options: .atomic)
        let aligned = raw.map { original in
          structure.rooms.first { $0.identifier == original.identifier }
        }
        if aligned.allSatisfy({ $0 != nil }) {
          survey.rooms = aligned.enumerated().map {
            Room($1!, id: "R\($0+1)", name: "Room \($0+1)")
          }
        } else {
          addIssue("Merged room IDs changed. The plan retains the original shared AR coordinates.")
        }
        try structure.export(to: folder.appendingPathComponent("roomplan/structure.usdz"))
      } catch {
        addIssue("Check room alignment. Structure export incomplete. " + error.localizedDescription)
      }
    }
    for (i, r) in raw.enumerated() {
      do { try r.export(to: folder.appendingPathComponent("roomplan/R\(i+1).usdz")) } catch {
        addIssue("Room \(i+1) USDZ unavailable.")
      }
    }
    survey.associate()
    if !survey.shots.isEmpty && !survey.shots.contains(where: { $0.depth != nil }) {
      addIssue("No synchronized depth maps were available. Refer to the RoomPlan geometry.")
    }
    if survey.shots.isEmpty { addIssue("No sharp photos were saved. Review the available video.") }
    if !Files.fm.fileExists(atPath: folder.appendingPathComponent("walkthrough.mov").path) {
      addIssue("Walkthrough unavailable.")
    }
    survey.status = survey.issues.isEmpty && !raw.isEmpty ? "Saved" : "Partial"
    do {
      if raw.isEmpty && survey.shots.isEmpty && elapsed < 1 {
        try? Files.fm.removeItem(at: folder)
        block("No scan was recorded. Try again in a well-lit space.")
      } else {
        try Files.save(survey)
        stage = .finished
      }
    } catch { block("Could not save the full survey. " + error.localizedDescription) }
    if background != .invalid {
      UIApplication.shared.endBackgroundTask(background)
      background = .invalid
    }
  }
}
