import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Keeps one reference frame in memory and lossless strips on disk. A mismatch
/// never advances the reference, so fast scrolling cannot silently omit content.
final class ScrollStitcher {
  struct Frame {
    let image: CGImage
    let gray: [UInt8]
    let sampleWidth: Int
    init(_ image: CGImage) throws {
      self.image = image
      let sampleWidth = min(128, image.width)
      self.sampleWidth = sampleWidth
      var bytes = [UInt8](repeating: 0, count: sampleWidth * image.height)
      let ok = bytes.withUnsafeMutableBytes { data -> Bool in
        guard let c = CGContext(data: data.baseAddress, width: sampleWidth, height: image.height,
          bitsPerComponent: 8, bytesPerRow: sampleWidth, space: CGColorSpaceCreateDeviceGray(),
          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        c.interpolationQuality = .low
        c.draw(image, in: CGRect(x: 0, y: 0, width: sampleWidth, height: image.height))
        return true
      }
      guard ok else { throw StitchError.message("无法读取拼接帧。") }
      gray = bytes
    }
  }
  enum StitchError: Error, LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let s) = self { return s }; return nil }
  }
  private var reference: Frame?
  private var strips: [(URL, Int)] = []
  private let folder: URL
  private(set) var height = 0
  private(set) var width = 0
  private(set) var preview: CGImage?
  private let maxPixels = 32_000_000
  init() throws {
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("Kacha-stitch-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }
  deinit { try? FileManager.default.removeItem(at: folder) }

  /// Positive offsets mean new content below the reference. Negative movement
  /// and duplicate frames are ignored, preserving the furthest captured point.
  static func offset(_ a: Frame, _ b: Frame) -> Int? {
    guard a.image.width == b.image.width, a.image.height == b.image.height else { return nil }
    let w = a.sampleWidth, h = a.image.height
    guard h >= 48 else { return nil }
    let margin = max(8, h / 10), limit = h * 3 / 4
    func score(_ dy: Int) -> Double {
      let start = margin + max(0, -dy), end = h - margin - max(0, dy)
      guard end - start >= max(20, h / 8) else { return .infinity }
      var sum = 0, count = 0, textured = 0
      for y in stride(from: start, to: end, by: max(2, h / 180)) {
        for x in stride(from: w / 8, to: w * 7 / 8, by: 3) {
          let v = Int(a.gray[(y + dy) * w + x])
          let next = Int(a.gray[(y + dy) * w + min(w - 1, x + 2)])
          if abs(v - next) > 8 { textured += 1 }
          sum += abs(v - Int(b.gray[y * w + x])); count += 1
        }
      }
      guard count > 0, textured > count / 150 else { return .infinity }
      return Double(sum) / Double(count)
    }
    if score(0) < 1.2 { return 0 }
    // Coarse pass, then a full-resolution refinement near several best peaks.
    let step = max(1, h / 300)
    let coarse = stride(from: -limit, through: limit, by: step)
      .map { ($0, score($0)) }.sorted { $0.1 < $1.1 }.prefix(5)
    var scores: [Int: Double] = [:]
    for (d, _) in coarse {
      for x in max(-limit, d - step)...min(limit, d + step) { scores[x] = score(x) }
    }
    let ranked = scores.sorted { $0.value < $1.value }
    guard let best = ranked.first, best.value < 10 else { return nil }
    // Repeated rows/flat areas are ambiguous: ask the user to scroll more slowly.
    if let alternative = ranked.first(where: { abs($0.key - best.key) > max(5, step * 2) }),
       alternative.value < best.value + 0.8 { return nil }
    return best.key
  }

  func append(_ image: CGImage) throws -> String {
    let frame = try Frame(image)
    guard let previous = reference else {
      guard image.width * image.height <= maxPixels else { throw StitchError.message("选区过大，请缩小后重试。") }
      width = image.width
      try store(image); reference = frame
      return "请在选区内缓慢向下滚动"
    }
    guard let delta = Self.offset(previous, frame) else { return "未找到可靠重叠，请向上回滚一点，再缓慢向下滚动" }
    guard delta > 0 else { return delta == 0 ? "等待滚动" : "已忽略向上回滚，继续向下即可" }
    guard height + delta <= 30_000, width * (height + delta) <= maxPixels else {
      throw StitchError.message("已达到长图尺寸上限，请完成保存后分段截图。")
    }
    guard let strip = image.cropping(to: CGRect(x: 0, y: image.height - delta, width: width, height: delta)) else {
      throw StitchError.message("无法裁剪增量图像。")
    }
    try store(strip); reference = frame
    return "已拼接 \(height) px"
  }
  private func store(_ image: CGImage) throws {
    let url = folder.appendingPathComponent("\(strips.count).png")
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
      throw StitchError.message("无法创建拼接缓存。")
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { throw StitchError.message("拼接缓存写入失败。") }
    let oldHeight = height
    strips.append((url, image.height)); height += image.height
    let ratio = min(128.0 / Double(width), 180.0 / Double(height))
    let w = max(1, Int(Double(width) * ratio)), h = max(1, Int(Double(height) * ratio))
    if let canvas = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
      let stripHeight = Double(image.height) / Double(height) * Double(h)
      if let preview, oldHeight > 0 { canvas.draw(preview, in: CGRect(x: 0, y: stripHeight, width: Double(w), height: Double(h) - stripHeight)) }
      canvas.draw(image, in: CGRect(x: 0, y: 0, width: Double(w), height: stripHeight))
      preview = canvas.makeImage()
    }
  }
  func finish(to url: URL) throws {
    guard width > 0, height > 0, let canvas = CGContext(data: nil, width: width, height: height,
      bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
      throw StitchError.message("没有可保存的长截图。")
    }
    var y = height
    for (file, h) in strips {
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw StitchError.message("拼接缓存损坏。") }
      y -= h; canvas.draw(image, in: CGRect(x: 0, y: y, width: width, height: h))
    }
    guard let result = canvas.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL,
      UTType.png.identifier as CFString, 1, nil) else { throw StitchError.message("无法生成长图。") }
    CGImageDestinationAddImage(dest, result, nil)
    guard CGImageDestinationFinalize(dest) else { throw StitchError.message("长图保存失败。") }
  }
}
