import Foundation
import CoreGraphics
import ImageIO

@main struct LiveTests {
  static func main() throws {
    let w = 240, fullHeight = 1600, viewport = 480
    var random: UInt64 = 581927
    var bytes = [UInt8](repeating: 255, count: w * fullHeight * 4)
    for y in 0..<fullHeight { for x in 0..<w {
      random = random &* 6364136223846793005 &+ 1442695040888963407
      let i = (y * w + x) * 4
      bytes[i] = UInt8((random >> 32) & 255); bytes[i+1] = UInt8((x * 7 + y * 3) % 256); bytes[i+2] = UInt8((y * 11) % 256)
    } }
    let provider = CGDataProvider(data: Data(bytes) as CFData)!
    let original = CGImage(width:w,height:fullHeight,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
      space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedLast.rawValue),
      provider:provider,decode:nil,shouldInterpolate:false,intent:.defaultIntent)!
    func frame(_ y:Int) -> CGImage { original.cropping(to:CGRect(x:0,y:y,width:w,height:viewport))! }
    let first = try ScrollStitcher.Frame(frame(0)), second = try ScrollStitcher.Frame(frame(83))
    print("offset", ScrollStitcher.offset(first,second) as Any); fflush(stdout)
    precondition(ScrollStitcher.offset(first,second) == 83, "must recover exact vertical shift")
    precondition(ScrollStitcher.offset(first,first) == 0, "must ignore stationary frames")
    precondition(ScrollStitcher.offset(second,first) == -83, "must identify reverse scroll")
    let stitcher = try ScrollStitcher()
    _ = try stitcher.append(frame(0)); _ = try stitcher.append(frame(83))
    _ = try stitcher.append(frame(83)); _ = try stitcher.append(frame(0))
    _ = try stitcher.append(frame(240)); _ = try stitcher.append(frame(398))
    precondition(stitcher.height == 878)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:dir) }
    let png = dir.appendingPathComponent("scroll.png")
    try stitcher.finish(to:png)
    let stitched = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(png as CFURL,nil)!,0,nil)!
    precondition(stitched.width == w && stitched.height == 878)
    // Decode both sides to the same byte layout; checks seams and vertical orientation.
    func rgba(_ image:CGImage) -> Data {
      let ctx = CGContext(data:nil,width:image.width,height:image.height,bitsPerComponent:8,bytesPerRow:image.width*4,
        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
      ctx.draw(image,in:CGRect(x:0,y:0,width:image.width,height:image.height))
      return Data(bytes:ctx.data!,count:image.width*image.height*4)
    }
    precondition(rgba(stitched) == rgba(original.cropping(to:CGRect(x:0,y:0,width:w,height:878))!), "stitch pixels must match source with no seam loss")
    let gifURL = dir.appendingPathComponent("capture.gif")
    let gif = try GIFWriter(url:gifURL,width:w,height:viewport,fps:15)
    try gif.append(frame(0), presentationTime: 10); try gif.append(frame(83), presentationTime: 10.4); try gif.finish()
    let source = CGImageSourceCreateWithURL(gifURL as CFURL,nil)!
    precondition(CGImageSourceGetCount(source) == 2)
    let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil)! as NSDictionary
    let delay = (properties[kCGImagePropertyGIFDictionary] as! NSDictionary)[kCGImagePropertyGIFDelayTime] as! Double
    precondition(abs(delay - 0.4) < 0.001, "GIF must preserve capture timing when frames arrive late")
    for index in 0..<2 {
      let image = CGImageSourceCreateImageAtIndex(source,index,nil)!
      precondition(image.width == w && image.height == viewport)
      let expected = rgba(frame(index == 0 ? 0 : 83)), actual = rgba(image)
      let a = [UInt8](actual), b = [UInt8](expected)
      for offset in stride(from:0,to:a.count,by:4) {
        precondition(abs(Int(a[offset])-Int(b[offset])) <= 36 && abs(Int(a[offset+1])-Int(b[offset+1])) <= 36 && abs(Int(a[offset+2])-Int(b[offset+2])) <= 85, "GIF frame must retain orientation and RGB332 colors")
      }
    }
    print("Native live tests passed: exact scroll shifts, duplicate/reverse handling, lossless seams, GIF decoding and colors")
  }
}
