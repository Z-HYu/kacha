import Cocoa
import ScreenCaptureKit
import CoreImage
import AVFoundation

final class LiveCapture: NSObject, SCStreamOutput, SCStreamDelegate, SCRecordingOutputDelegate {
  let mode: String
  let url: URL
  private var stream: SCStream?
  private var recording: SCRecordingOutput?
  private var finishWaiter: CheckedContinuation<Void, Error>?
  private var recordingFinished = false
  private var recordingError: Error?
  private let queue = DispatchQueue(label: "com.kacha.live", qos: .userInitiated)
  private let context = CIContext(options: [.cacheIntermediates: false])
  private var stitcher: ScrollStitcher?
  private var gif: GIFWriter?
  private var began = Date()
  private var lastProgress = Date.distantPast
  private var lastFrame = CMTime.invalid
  private var processingError: Error?
  private var stopping = false
  private var started = false
  var preview: ((CGImage) -> Void)?
  var progress: ((Int, Double, String) -> Void)?
  var interrupted: ((String) -> Void)?
  var scrollObservation: ((Int, Bool) -> Void)?

  init(mode: String) throws {
    self.mode = mode
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Kacha", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    url = folder.appendingPathComponent("\(UUID().uuidString).\(mode == "scroll" ? "png" : mode)")
    super.init()
  }
  func start(displayID: CGDirectDisplayID, rect: CGRect, scale: Double, fps: Int,
      systemAudio: Bool, microphone: Bool) async throws {
    if microphone {
      let allowed = await AVCaptureDevice.requestAccess(for: .audio)
      guard allowed else { throw ScrollStitcher.StitchError.message("麦克风未授权。可关闭麦克风选项后录制。") }
    }
    // Include off-screen windows: our control panel may be in another Space
    // during the transition out of the selection overlay.
    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
      throw ScrollStitcher.StitchError.message("显示器已断开。")
    }
    let ownContent = try await SCShareableContent.currentProcess
    let ownApps = ownContent.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
    guard !ownApps.isEmpty else {
      throw ScrollStitcher.StitchError.message("录制面板尚未就绪，请重新开始录制。")
    }
    let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
    let config = SCStreamConfiguration()
    config.sourceRect = rect
    var w = Int((rect.width * scale).rounded()), h = Int((rect.height * scale).rounded())
    if mode == "gif" { let ratio = min(1, 640 / Double(max(w, h))); w = max(2, Int(Double(w) * ratio)); h = max(2, Int(Double(h) * ratio)) }
    if mode == "mp4" || mode == "mov" { w = max(2, w / 2 * 2); h = max(2, h / 2 * 2) }
    config.width = w; config.height = h
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.colorSpaceName = CGColorSpace.sRGB
    config.showsCursor = mode != "scroll"
    config.queueDepth = 3
    config.minimumFrameInterval = CMTime(value: 1, timescale: Int32(mode == "scroll" ? 30 : mode == "gif" ? 15 : fps))
    config.capturesAudio = systemAudio && (mode == "mp4" || mode == "mov")
    config.captureMicrophone = microphone && (mode == "mp4" || mode == "mov")
    config.excludesCurrentProcessAudio = true
    let capture = SCStream(filter: filter, configuration: config, delegate: self)
    stream = capture
    if mode == "scroll" { stitcher = try ScrollStitcher() }
    if mode == "gif" { gif = try GIFWriter(url: url, width: w, height: h, fps: 15) }
    if mode == "mp4" || mode == "mov" {
      let outputConfig = SCRecordingOutputConfiguration()
      outputConfig.outputURL = url
      outputConfig.videoCodecType = .h264
      outputConfig.outputFileType = mode == "mov" ? .mov : .mp4
      let output = SCRecordingOutput(configuration: outputConfig, delegate: self)
      try capture.addRecordingOutput(output); recording = output
    } else {
      try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
    }
    began = Date()
    try await capture.startCapture()
    started = true
  }
  func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, sampleBuffer.isValid, processingError == nil else { return }
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
       let status = attachments.first?[.status] as? Int, status != SCFrameStatus.complete.rawValue { return }
    let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
    if lastFrame.isValid && CMTimeCompare(time, lastFrame) <= 0 { return }
    lastFrame = time
    do {
      try autoreleasepool {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer), let image = context.createCGImage(
          CIImage(cvPixelBuffer: buffer), from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))) else { return }
        let message: String
        if let stitcher { message = try stitcher.append(image) }
        else { try gif?.append(image, presentationTime: time.seconds); message = "GIF 录制中 · 最长 60 秒" }
        if let stitcher {
          let height = stitcher.height, mismatch = message.hasPrefix("未找到")
          DispatchQueue.main.async { [weak self] in self?.scrollObservation?(height, mismatch) }
        }
        if Date().timeIntervalSince(lastProgress) > 0.2 {
          lastProgress = Date(); let height = stitcher?.height ?? image.height
          let seconds = Date().timeIntervalSince(began)
          let thumbnail = stitcher?.preview
          DispatchQueue.main.async { [weak self] in
            self?.progress?(height, seconds, message)
            if let thumbnail { self?.preview?(thumbnail) }
          }
        }
      }
    } catch {
      processingError = error
      DispatchQueue.main.async { [weak self] in self?.progress?(self?.stitcher?.height ?? 0, 0, error.localizedDescription) }
    }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    DispatchQueue.main.async { [weak self] in self?.interrupted?(error.localizedDescription) }
  }
  func finish(cancel: Bool) async throws -> URL? {
    guard !stopping else { throw ScrollStitcher.StitchError.message("正在结束录制。") }
    stopping = true
    do {
      try await stream?.stopCapture()
      if recording != nil && started {
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
          DispatchQueue.main.async { [self] in
            if let recordingError { waiter.resume(throwing: recordingError) }
            else if recordingFinished { waiter.resume() }
            else {
              finishWaiter = waiter
              DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
                guard let self, let pending = self.finishWaiter else { return }
                self.finishWaiter = nil
                pending.resume(throwing: ScrollStitcher.StitchError.message("录制文件结束超时，请重新录制。"))
              }
            }
          }
        }
      } else {
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
          queue.async { [self] in
            do {
              if !cancel { if let stitcher { try stitcher.finish(to: url) }; try gif?.finish() }
              waiter.resume()
            } catch { waiter.resume(throwing: error) }
          }
        }
      }
      if cancel { try? FileManager.default.removeItem(at: url); return nil }
      return url
    } catch {
      try? FileManager.default.removeItem(at: url)
      throw error
    }
  }
  func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {}
  func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
    DispatchQueue.main.async { [self] in recordingFinished = true; finishWaiter?.resume(); finishWaiter = nil }
  }
  func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
    DispatchQueue.main.async { [self] in
      recordingError = error; finishWaiter?.resume(throwing: error); finishWaiter = nil
      if !stopping { interrupted?(error.localizedDescription) }
    }
  }
}
