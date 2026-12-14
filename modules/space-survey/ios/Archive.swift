import Foundation
import zlib

extension Data {
  fileprivate mutating func u16(_ n: UInt16) {
    var v = n.littleEndian
    Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
  }
  fileprivate mutating func u32(_ n: UInt32) {
    var v = n.littleEndian
    Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
  }
  fileprivate mutating func u64(_ n: UInt64) {
    var v = n.littleEndian
    Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
  }
}

// Stored entries avoid recompressing HEVC and JPEG. Sizes and offsets can exceed 4 GiB.
enum Archive {
  static func contents(_ base: URL) throws -> [(String, URL)] {
    var result: [(String, URL)] = []
    for file in try Files.fm.contentsOfDirectory(
      at: base, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)
    {
      let values = try file.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
      if values.isSymbolicLink == true { continue }
      if values.isDirectory == true {
        result += try contents(file).map { (file.lastPathComponent + "/" + $0.0, $0.1) }
      } else {
        result.append((file.lastPathComponent, file))
      }
    }
    return result.sorted { $0.0 < $1.0 }
  }
  static func zip(_ files: [(String, URL)], to url: URL) throws {
    try Data().write(to: url)
    let out = try FileHandle(forWritingTo: url)
    defer { try? out.close() }
    var central = Data()
    let limit = UInt64(UInt32.max)
    for (name, file) in files {
      try Task.checkCancellation()
      let size = UInt64(try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
      let pos = try out.offset()
      let large = size >= limit
      let version: UInt16 = (large || pos >= limit) ? 45 : 20
      let length = UInt32(clamping: size)
      let bytes = Data(name.utf8)
      func header(_ crc: UInt32, _ directory: Bool) -> Data {
        var d = Data()
        var ext = Data()
        if large {
          ext.u64(size)
          ext.u64(size)
        }
        if directory && pos >= limit { ext.u64(pos) }
        if directory {
          d.u32(0x0201_4b50)
          d.u16(45)
        } else {
          d.u32(0x0403_4b50)
        }
        d.u16(version)
        d.u16(0x0800)
        d.u16(0)
        d.u16(0)
        d.u16(33)
        d.u32(crc)
        d.u32(length)
        d.u32(length)
        d.u16(UInt16(bytes.count))
        d.u16(UInt16(ext.isEmpty ? 0 : ext.count + 4))
        if directory {
          d.u16(0)
          d.u16(0)
          d.u16(0)
          d.u32(0)
          d.u32(UInt32(clamping: pos))
        }
        d.append(bytes)
        if !ext.isEmpty {
          d.u16(1)
          d.u16(UInt16(ext.count))
          d.append(ext)
        }
        return d
      }
      let local = header(0, false)
      try out.write(contentsOf: local)
      let input = try FileHandle(forReadingFrom: file)
      defer { try? input.close() }
      var crc: uLong = 0
      var total: UInt64 = 0
      while true {
        try Task.checkCancellation()
        let n: Int = try autoreleasepool {
          guard let data = try input.read(upToCount: 1024 * 1024), !data.isEmpty else { return 0 }
          crc = data.withUnsafeBytes {
            crc32(crc, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count))
          }
          try out.write(contentsOf: data)
          return data.count
        }
        if n == 0 { break }
        total += UInt64(n)
      }
      guard total == size else { throw MediaError("File changed during export. Please try again.") }
      let end = try out.offset()
      try out.seek(toOffset: pos + 14)
      var stamp = Data()
      stamp.u32(UInt32(crc))
      try out.write(contentsOf: stamp)
      try out.seek(toOffset: end)
      central.append(header(UInt32(crc), true))
    }
    let start = try out.offset()
    let count = UInt64(files.count)
    let length = UInt64(central.count)
    try out.write(contentsOf: central)
    var tail = Data()
    if start >= limit || length >= limit || count >= 65535 {
      tail.u32(0x0606_4b50)
      tail.u64(44)
      tail.u16(45)
      tail.u16(45)
      tail.u32(0)
      tail.u32(0)
      tail.u64(count)
      tail.u64(count)
      tail.u64(length)
      tail.u64(start)
      tail.u32(0x0706_4b50)
      tail.u32(0)
      tail.u64(start + length)
      tail.u32(1)
    }
    tail.u32(0x0605_4b50)
    tail.u16(0)
    tail.u16(0)
    tail.u16(UInt16(clamping: count))
    tail.u16(UInt16(clamping: count))
    tail.u32(UInt32(clamping: length))
    tail.u32(UInt32(clamping: start))
    tail.u16(0)
    try out.write(contentsOf: tail)
    try out.synchronize()
  }
}
