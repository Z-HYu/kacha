import Foundation
import CoreGraphics

/// Original RGB332 GIF encoder. Bounded, streaming output; no external codec or
/// full-animation frame buffer. Frequent LZW clears trade size for predictable RAM.
final class GIFWriter {
  private let file: FileHandle
  private let width: Int
  private let height: Int
  private let fps: Int
  private(set) var frames = 0
  private var closed = false
  private var previousTime: Double?
  private var firstTime: Double?
  private var delayOffset: UInt64?
  init(url: URL, width: Int, height: Int, fps: Int) throws {
    self.width = width; self.height = height; self.fps = fps
    FileManager.default.createFile(atPath: url.path, contents: nil)
    file = try FileHandle(forWritingTo: url)
    var header = Array("GIF89a".utf8) + Self.word(width) + Self.word(height) + [0xF7, 0, 0]
    for i in 0..<256 { header += [UInt8((i >> 5) * 255 / 7), UInt8(((i >> 2) & 7) * 255 / 7), UInt8((i & 3) * 255 / 3)] }
    header += [0x21, 0xFF, 11] + Array("NETSCAPE2.0".utf8) + [3, 1, 0, 0, 0]
    try file.write(contentsOf: Data(header))
  }
  static func word(_ n: Int) -> [UInt8] { [UInt8(n & 255), UInt8((n >> 8) & 255)] }
  func append(_ image: CGImage, presentationTime: Double? = nil) throws {
    if let time = presentationTime, time.isFinite {
      if let firstTime, time - firstTime >= 60 {
        throw ScrollStitcher.StitchError.message("GIF 已达 60 秒上限，请完成保存。")
      }
      if let previousTime, let delayOffset {
        let end = try file.offset()
        let delay = max(2, min(6000, Int((time * 100).rounded() - (previousTime * 100).rounded())))
        try file.seek(toOffset: delayOffset)
        try file.write(contentsOf: Data(Self.word(delay)))
        try file.seek(toOffset: end)
      }
      if firstTime == nil { firstTime = time }
      previousTime = time
    }
    guard !closed, frames < 900 else { throw ScrollStitcher.StitchError.message("GIF 已达 60 秒上限，请完成保存。") }
    guard try file.offset() < 128_000_000 else { throw ScrollStitcher.StitchError.message("GIF 已达 128 MB 上限，请完成保存。") }
    var rgba = [UInt8](repeating: 0, count: width * height * 4)
    let ok = rgba.withUnsafeMutableBytes { bytes -> Bool in
      guard let ctx = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height)); return true
    }
    guard ok else { throw ScrollStitcher.StitchError.message("GIF 帧转换失败。") }
    var bytes: [UInt8] = [], bits = 0, value = 0
    func emit(_ code: Int) {
      value |= code << bits; bits += 9
      while bits >= 8 { bytes.append(UInt8(value & 255)); value >>= 8; bits -= 8 }
    }
    emit(256)
    for i in 0..<(width * height) {
      if i > 0 && i % 200 == 0 { emit(256) }
      emit(Int(rgba[i * 4] & 0xE0) | Int((rgba[i * 4 + 1] >> 3) & 0x1C) | Int(rgba[i * 4 + 2] >> 6))
    }
    emit(257); if bits > 0 { bytes.append(UInt8(value & 255)) }
    let delay = max(2, ((frames + 1) * 100 + fps / 2) / fps - (frames * 100 + fps / 2) / fps)
    let control: [UInt8] = [0x21, 0xF9, 4, 0] + Self.word(delay) + [0, 0]
    let descriptor: [UInt8] = [0x2C, 0, 0, 0, 0] + Self.word(width) + Self.word(height) + [0, 8]
    delayOffset = try file.offset() + 4
    try file.write(contentsOf: Data(control + descriptor))
    for offset in stride(from: 0, to: bytes.count, by: 255) {
      let count = min(255, bytes.count - offset)
      try file.write(contentsOf: Data([UInt8(count)] + bytes[offset..<(offset + count)]))
    }
    try file.write(contentsOf: Data([0])); frames += 1
  }
  func finish() throws {
    guard !closed else { return }; closed = true
    try file.write(contentsOf: Data([0x3B])); try file.close()
    guard frames > 0 else { throw ScrollStitcher.StitchError.message("没有收到 GIF 帧。") }
  }
  deinit { try? file.close() }
}
