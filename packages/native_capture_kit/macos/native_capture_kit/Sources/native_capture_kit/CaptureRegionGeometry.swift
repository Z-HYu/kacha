import CoreGraphics

// All regions crossing the bridge use display-local, top-left logical points.
// Kept independent of Flutter/Vision so geometry can be verified with Swift alone.
enum CaptureRegionGeometry {
  static func localWindow(_ rect: CGRect, display: CGRect) -> CGRect? {
    let visible = rect.intersection(display)
    guard !visible.isNull, visible.width >= 32, visible.height >= 24 else { return nil }
    return visible.offsetBy(dx: -display.minX, dy: -display.minY)
  }

  static func visionRect(_ rect: CGRect, size: CGSize) -> CGRect {
    CGRect(x: rect.minX * size.width, y: (1 - rect.maxY) * size.height,
      width: rect.width * size.width, height: rect.height * size.height)
      .intersection(CGRect(origin: .zero, size: size))
  }

  static func paragraphs(_ lines: [CGRect], size: CGSize) -> [CGRect] {
    let bounds = CGRect(origin: .zero, size: size)
    let ordered = lines.filter { !$0.isNull && $0.width >= 12 && $0.height >= 6 }
      .sorted { $0.minY == $1.minY ? $0.minX < $1.minX : $0.minY < $1.minY }
    var groups: [(rect: CGRect, last: CGRect)] = []
    for line in ordered.prefix(240) {
      // Compare with the last line, not the union, to avoid merging columns.
      if let index = groups.indices.reversed().first(where: { index in
        let last = groups[index].last
        let gap = line.minY - last.maxY
        let overlap = min(last.maxX, line.maxX) - max(last.minX, line.minX)
        return gap >= -2 && gap <= max(8, min(last.height, line.height) * 0.9)
          && abs(last.minX - line.minX) <= max(14, last.height)
          && overlap >= min(last.width, line.width) * 0.6
          && max(last.height, line.height) <= min(last.height, line.height) * 1.6
      }) {
        groups[index] = (groups[index].rect.union(line), line)
      } else {
        groups.append((line, line))
      }
    }
    return groups.prefix(120).map { $0.rect.insetBy(dx: -5, dy: -4).intersection(bounds) }
  }

  static func distinct(_ rects: [CGRect]) -> [CGRect] {
    var result: [CGRect] = []
    for rect in rects where !rect.isNull && rect.width >= 24 && rect.height >= 12 {
      let duplicate = result.contains { other in
        let intersection = rect.intersection(other)
        let area = intersection.isNull ? 0 : intersection.width * intersection.height
        let union = rect.width * rect.height + other.width * other.height - area
        return union > 0 && area / union > 0.9
      }
      if !duplicate { result.append(rect) }
    }
    return result
  }
}
