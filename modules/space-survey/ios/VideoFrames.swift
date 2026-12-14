import AVFoundation
import UIKit

struct FrameReference: Codable, Hashable {
  var logIndex: Int
  var presentationTime: Double
}

enum VideoFrames {
  static let movie = "walkthrough.mov"
  // Only retire an original after a lossless metadata match AND successful movie decoding.
  // JPEGS remain a crash-safe journal until the replacement survey index is committed.
  static func consolidate(_ survey: inout Survey, base: URL, frames: [RecordedFrame]) {
    let url = base.appendingPathComponent(movie)
    guard !frames.isEmpty, Files.fm.fileExists(atPath: url.path) else { return }
    let candidates = Dictionary(
      survey.shots.indices.compactMap { i -> (Double, Int)? in
        let s = survey.shots[i]
        guard s.videoFrame == nil, s.pixels.count == 2, max(s.pixels[0], s.pixels[1]) <= 1920,
          s.file == "photos/" + s.id + ".jpg"
        else { return nil }
        return (s.time, i)
      }, uniquingKeysWith: { a, _ in a })
    guard !candidates.isEmpty else { return }
    let asset = AVURLAsset(url: url)
    guard let track = asset.tracks(withMediaType: .video).first,
      let reader = try? AVAssetReader(asset: asset)
    else { return }
    let stream = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
      ])
    stream.alwaysCopiesSampleData = false
    guard reader.canAdd(stream) else { return }
    reader.add(stream)
    guard reader.startReading() else { return }
    var verified = [Int: FrameReference]()
    var n = 0
    while let sample = stream.copyNextSampleBuffer() {
      guard let image = CMSampleBufferGetImageBuffer(sample) else { continue }
      guard n < frames.count else {
        reader.cancelReading()
        return
      }
      let row = frames[n]
      let f = row.frame
      let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
      guard row.index == n, abs(pts - f.time) < 0.002 else {
        reader.cancelReading()
        return
      }
      n += 1
      guard let i = candidates[f.time], f.tracking else { continue }
      let shot = survey.shots[i]
      if f.room == shot.room && f.pose == shot.pose && f.intrinsics == shot.intrinsics
        && f.pixels == shot.pixels
        && f.pixels == [CVPixelBufferGetWidth(image), CVPixelBufferGetHeight(image)]
      {
        verified[i] = FrameReference(logIndex: row.index, presentationTime: pts)
      }
    }
    guard reader.status == .completed, n == frames.count else { return }
    for (i, ref) in verified {
      survey.shots[i].file = movie
      survey.shots[i].videoFrame = ref
    }
  }
  static func retireVerified(_ s: Survey, base: URL) {
    for frame in s.shots where frame.videoFrame != nil && frame.file == movie {
      try? Files.fm.removeItem(at: base.appendingPathComponent("photos/" + frame.id + ".jpg"))
    }
  }
  // Never block Swift's cooperative worker threads behind the movie decoder.
  // Run bounded, serial, on-demand reads and release temporary pixel buffers per view.
  private static let previews = DispatchQueue(
    label: "app.reflect.spacesurvey.previews", qos: .userInitiated)
  static func load(_ shot: Shot, at base: URL, size: Int) async -> UIImage? {
    guard !Task.isCancelled else { return nil }
    return await withCheckedContinuation { continuation in
      previews.async {
        let result = autoreleasepool { image(shot, at: base, size: size) }
        continuation.resume(returning: result)
      }
    }
  }
  private static let cache: NSCache<NSString, UIImage> = {
    let c = NSCache<NSString, UIImage>()
    c.totalCostLimit = 12 * 1024 * 1024
    return c
  }()
  static func image(_ shot: Shot, at base: URL, size: Int) -> UIImage? {
    let url = base.appendingPathComponent(shot.file)
    guard let ref = shot.videoFrame else { return Draw.thumbnail(url, size: size) }
    let key = "\(url.path):\(shot.id):\(size)" as NSString
    if let preview = cache.object(forKey: key) { return preview }
    let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: size, height: size)
    // Seek inside the frame, away from the rounded boundary where AVFoundation
    // can return its predecessor. Writer cadence is at least 26 ms.
    generator.requestedTimeToleranceBefore = .zero
    generator.requestedTimeToleranceAfter = generator.requestedTimeToleranceBefore
    var actual = CMTime.invalid
    if let cg = try? generator.copyCGImage(
      at: CMTime(seconds: ref.presentationTime, preferredTimescale: 60000)
        + CMTime(value: 2, timescale: 1000), actualTime: &actual),
      abs(actual.seconds - ref.presentationTime) < 0.0021
    {
      let image = UIImage(cgImage: cg)
      if size <= 512 { cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height) }
      return image
    }
    return Draw.thumbnail(base.appendingPathComponent("photos/" + shot.id + ".jpg"), size: size)
  }
}
