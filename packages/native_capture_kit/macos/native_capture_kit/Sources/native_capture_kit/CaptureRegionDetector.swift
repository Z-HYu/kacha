import CoreGraphics
import Vision

struct DetectedCaptureRegion {
  let rect: CGRect
  let kind: String
}

final class CaptureRegionDetector {
  private let rectangles = VNDetectRectanglesRequest()
  private let text = VNDetectTextRectanglesRequest()

  init() {
    rectangles.maximumObservations = 48
    rectangles.minimumConfidence = 0.65
    rectangles.minimumSize = 0.035
    rectangles.minimumAspectRatio = 0.08
    rectangles.quadratureTolerance = 8
    text.reportCharacterBoxes = false
  }

  func cancel() { rectangles.cancel(); text.cancel() }

  func detect(image: CGImage, size: CGSize) throws -> [DetectedCaptureRegion] {
    // Bound Vision's working image on large Retina/multi-monitor captures.
    let scale = min(1, 2048 / CGFloat(max(image.width, image.height)))
    var input = image
    if scale < 1, let context = CGContext(data: nil,
      width: max(1, Int(CGFloat(image.width) * scale)),
      height: max(1, Int(CGFloat(image.height) * scale)), bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
      context.interpolationQuality = .high
      context.draw(image, in: CGRect(x: 0, y: 0, width: context.width, height: context.height))
      input = context.makeImage() ?? image
    }
    try VNImageRequestHandler(cgImage: input, options: [:]).perform([rectangles, text])
    let boxes = CaptureRegionGeometry.distinct((rectangles.results ?? []).map {
      CaptureRegionGeometry.visionRect($0.boundingBox, size: size)
    })
    var regions = boxes.filter { $0.width >= 48 && $0.height >= 28
      && $0.width * $0.height < size.width * size.height * 0.92 }.map {
      DetectedCaptureRegion(rect: $0, kind: "rectangle")
    }
    let lines = (text.results ?? []).map {
      CaptureRegionGeometry.visionRect($0.boundingBox, size: size)
    }
    regions += CaptureRegionGeometry.distinct(CaptureRegionGeometry.paragraphs(lines, size: size)).map {
      DetectedCaptureRegion(rect: $0, kind: "text")
    }
    return regions
  }
}
