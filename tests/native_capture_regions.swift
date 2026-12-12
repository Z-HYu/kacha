import AppKit

@main
struct CaptureRegionTests {
  static func main() throws {
    let display = CGRect(x: -1440, y: -900, width: 1440, height: 900)
    let clipped = CaptureRegionGeometry.localWindow(
      CGRect(x: -1600, y: -800, width: 600, height: 500), display: display)
    precondition(clipped == CGRect(x: 0, y: 100, width: 440, height: 500))
    precondition(CaptureRegionGeometry.localWindow(CGRect(x: 10, y: 10, width: 100, height: 100), display: display) == nil)
    let converted = CaptureRegionGeometry.visionRect(CGRect(x: 0.1, y: 0.6, width: 0.3, height: 0.2),
      size: CGSize(width: 1000, height: 500))
    precondition(abs(converted.minY - 100) < 0.001 && converted.width == 300)
    let paragraphs = CaptureRegionGeometry.paragraphs([
      CGRect(x: 20, y: 20, width: 150, height: 16),
      CGRect(x: 20, y: 42, width: 130, height: 16),
      CGRect(x: 240, y: 20, width: 150, height: 16),
      CGRect(x: 240, y: 42, width: 130, height: 16),
      CGRect(x: 20, y: 110, width: 120, height: 16)
    ], size: CGSize(width: 500, height: 300))
    precondition(paragraphs.count == 3, "Must merge nearby lines, not columns or separate paragraphs")
    let rect = CGRect(x: 10, y: 10, width: 100, height: 100)
    precondition(CaptureRegionGeometry.distinct([rect, rect.insetBy(dx: 1, dy: 1)]).count == 1)

    // Exercise the production Vision detector against a synthetic screen, no TCC access.
    let size = CGSize(width: 1200, height: 800)
    let context = CGContext(data: nil, width: 1200, height: 800, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(NSColor.lightGray.cgColor)
    context.fill(CGRect(origin: .zero, size: size))
    let card = CGRect(x: 100, y: 160, width: 450, height: 480)
    context.setFillColor(NSColor.white.cgColor); context.fill(card)
    context.setStrokeColor(NSColor.black.cgColor); context.setLineWidth(3); context.stroke(card)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    for (index, text) in ["Kacha region detection", "Select a card with one click", "Text stays on your device"].enumerated() {
      (text as NSString).draw(at: CGPoint(x: 125, y: 550 - index * 34),
        withAttributes: [.font: NSFont.systemFont(ofSize: 23), .foregroundColor: NSColor.black])
    }
    NSGraphicsContext.restoreGraphicsState()
    let regions = try CaptureRegionDetector().detect(image: context.makeImage()!, size: size)
    precondition(regions.contains { $0.kind == "rectangle" && abs($0.rect.minX - 100) < 15
      && abs($0.rect.minY - 160) < 15 && abs($0.rect.width - 450) < 25 }, "Must detect the card bounds")
    precondition(regions.contains { $0.kind == "text" && $0.rect.width > 100 }, "Must detect text blocks")
    let retina = CGContext(data: nil, width: 2400, height: 1600, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    retina.draw(context.makeImage()!, in: CGRect(x: 0, y: 0, width: 2400, height: 1600))
    let scaled = try CaptureRegionDetector().detect(image: retina.makeImage()!, size: size)
    precondition(scaled.contains { $0.kind == "rectangle" && abs($0.rect.minX - 100) < 15
      && abs($0.rect.width - 450) < 25 }, "Retina/downsampling must preserve logical coordinates")
    print("Native region tests passed: coordinate clipping, Vision Y flip, paragraph grouping, deduplication; synthetic image: \(regions.count) regions")
  }
}
