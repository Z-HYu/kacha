import Cocoa
import FlutterMacOS
import ScreenCaptureKit
import CoreImage
import Carbon
import Vision
import UniformTypeIdentifiers
import OSLog

final class SnapshotTexture: NSObject, FlutterTexture {
  var buffer: CVPixelBuffer
  init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? { .passRetained(buffer) }
}

struct FrozenDisplay {
  let screen: NSScreen
  let texture: SnapshotTexture
  let textureId: Int64
  let image: CGImage
  let descriptor: DisplaySnapshot
}

public final class NativeCaptureKitPlugin: NSObject, FlutterPlugin, CaptureHostApi, NSWindowDelegate {
  let registrar: FlutterPluginRegistrar
  let events: CaptureFlutterApi
  let context = CIContext(options: [.cacheIntermediates: false])
  var liveCapture: LiveCapture?
  var automaticScroll: AutomaticScroll?
  var liveWindows: [NSWindow] = []
  var liveLabel: NSTextField?
  var livePreview: NSImageView?
  var finishingLive = false
  var liveTimer: Timer?
  var privacyTextures: [String: (SnapshotTexture, Int64)] = [:]
  var frames: [String: FrozenDisplay] = [:]
  var regionCache: [String: [CaptureRegion]] = [:]
  var regionWaiters: [String: [(Result<[CaptureRegion], Error>) -> Void]] = [:]
  var regionRequests: [String: CaptureRegionDetector] = [:]
  let regionQueue = DispatchQueue(label: "com.kacha.regions", qos: .userInitiated)
  var sessionId: String?
  var activeDisplayId = ""
  var capturing = false
  var requestedAutoScrollPermission = false
  var requestedScreenPermission = false
  var permissionReviewRequired = false
  var selectionLocked = false
  var restoreMainAfterCapture = false
  var captureFromHotkey = false
  var previousApplication: NSRunningApplication?
  var noticePanel: NSPanel?
  var dismissNotice: DispatchWorkItem?
  let hotkeyLogger = Logger(subsystem: "com.kacha.kacha", category: "CaptureHotkey")
  var frozenWindows: [NSWindow] = []
  var pins: [NSWindow] = []
  var mouseTimer: Timer?
  var previousFrame: NSRect?
  var previousStyle: NSWindow.StyleMask?
  var statusItem: NSStatusItem?
  var shortcutLabel: String?
  var hotKey: EventHotKeyRef?
  var hotKeyHandler: EventHandlerRef?
  var screenObserver: NSObjectProtocol?
  var window: NSWindow? { registrar.view?.window }

  init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    events = CaptureFlutterApi(binaryMessenger: registrar.messenger)
    super.init()
    installMenuAndHotkey()
    screenObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      guard let self else { return }
      if self.liveCapture != nil {
        self.finishLiveCapture(cancel: true) { _ in }
        self.events.onCaptureInterrupted(reason: "显示器配置已改变，录制已停止。") { _ in }
        return
      }
      guard self.sessionId != nil else { return }
      self.cleanup()
      self.events.onCaptureInterrupted(reason: "显示器配置已改变，请重新截图。") { _ in }
    }
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = NativeCaptureKitPlugin(registrar: registrar)
    CaptureHostApiSetup.setUp(binaryMessenger: registrar.messenger, api: plugin)
    registrar.publish(plugin)
  }

  deinit {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
    if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
    mouseTimer?.invalidate()
  }

  func capabilities() throws -> CaptureCapabilities {
    CaptureCapabilities(screenshot: true, ocr: true, pin: true, captureShortcut: shortcutLabel, liveCapture: true, settings: true)
  }
  func checkScreenCapturePermission() throws -> CapturePermission {
    !permissionReviewRequired && CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
  }
  func openScreenCaptureSettings() throws {
    permissionReviewRequired = false
    // Only this explicit UI action may request access. Hotkeys and capture
    // attempts must never create a permission-prompt loop.
    if !CGPreflightScreenCaptureAccess() && !requestedScreenPermission {
      requestedScreenPermission = true
      _ = CGRequestScreenCaptureAccess()
    }
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }

  func startCaptureSession(fromHotkey: Bool, completion: @escaping (Result<CaptureSession, Error>) -> Void) {
    guard !capturing, sessionId == nil, liveCapture == nil else {
      completion(.failure(failure("busy", "已有截图正在进行。"))); return
    }
    guard !permissionReviewRequired, CGPreflightScreenCaptureAccess() else {
      if fromHotkey { showCaptureNotice("尚未授权屏幕录制，请从菜单栏打开 Kacha 完成授权。") }
      completion(.failure(failure("permission-required", "尚未获得屏幕录制权限，请点击“开启屏幕录制权限”。如已开启，请退出并重新打开当前应用。")))
      return
    }
    capturing = true
    captureFromHotkey = fromHotkey
    restoreMainAfterCapture = !fromHotkey && window?.isVisible == true
    previousApplication = NSWorkspace.shared.frontmostApplication
    window?.orderOut(nil)
    Task { @MainActor in
      do {
        // macOS can still revoke access or request periodic review after preflight.
        // No overlay is shown until every display has been captured successfully.
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        // Quartz supplies front-to-back window order in the same global coordinate
        // space as CGDisplayBounds. Read before creating any capture overlays.
        let windowInfo = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
          kCGNullWindowID) as? [[String: Any]] ?? []
        let screens = NSScreen.screens
        for screen in screens {
          guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
                let display = content.displays.first(where: { $0.displayID == number.uint32Value }) else { continue }
          let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
          let config = SCStreamConfiguration()
          config.width = Int(screen.frame.width * screen.backingScaleFactor)
          config.height = Int(screen.frame.height * screen.backingScaleFactor)
          config.pixelFormat = kCVPixelFormatType_32BGRA
          config.showsCursor = false
          config.colorSpaceName = CGColorSpace.sRGB
          let sample = try await SCScreenshotManager.captureSampleBuffer(contentFilter: filter, configuration: config)
          guard let buffer = CMSampleBufferGetImageBuffer(sample),
                let image = context.createCGImage(CIImage(cvPixelBuffer: buffer),
                  from: CGRect(x: 0, y: 0, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer))) else {
            throw failure("capture-failed", "无法读取屏幕图像。")
          }
          let texture = SnapshotTexture(buffer)
          let textureId = registrar.textures.register(texture)
          registrar.textures.textureFrameAvailable(textureId)
          let id = String(display.displayID)
          let descriptor = DisplaySnapshot(displayId: id, textureId: textureId,
            logicalX: screen.frame.minX, logicalY: screen.frame.minY,
            logicalWidth: screen.frame.width, logicalHeight: screen.frame.height,
            devicePixelRatio: Double(CVPixelBufferGetWidth(buffer)) / screen.frame.width,
            regions: windowInfo.compactMap { info in
              guard let pid = info[kCGWindowOwnerPID as String] as? Int,
                    pid != ProcessInfo.processInfo.processIdentifier,
                    info[kCGWindowLayer as String] as? Int == 0,
                    (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                    let dictionary = info[kCGWindowBounds as String] as? [String: Any],
                    let rect = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                    let local = CaptureRegionGeometry.localWindow(rect,
                      display: CGDisplayBounds(display.displayID)) else { return nil }
              return CaptureRegion(x: local.minX, y: local.minY, width: local.width,
                height: local.height, kind: "window")
            })
          frames[id] = FrozenDisplay(screen: screen, texture: texture,
            textureId: textureId, image: image, descriptor: descriptor)
        }
        guard !frames.isEmpty else { throw failure("no-display", "没有可用的显示器。") }
        let id = UUID().uuidString
        sessionId = id
        activeDisplayId = frames.first(where: { $0.value.screen.frame.contains(NSEvent.mouseLocation) })?.key ?? frames.keys.sorted()[0]
        showOverlays()
        capturing = false
        completion(.success(CaptureSession(sessionId: id, activeDisplayId: activeDisplayId,
          displays: frames.values.map(\.descriptor).sorted { $0.displayId < $1.displayId })))
      } catch {
        let nativeError = error as NSError
        if nativeError.domain == SCStreamErrorDomain && nativeError.code == SCStreamError.Code.userDeclined.rawValue {
          // Preflight can remain true after a periodic-review refusal. Require
          // an explicit permission action before another attempt in this process.
          permissionReviewRequired = true
        }
        capturing = false
        cleanup()
        if fromHotkey { showCaptureNotice("本次截图未完成，请从菜单栏打开 Kacha 检查屏幕录制权限。") }
        completion(.failure(failure("capture-denied", "截图未完成。请允许屏幕录制权限后重试。\n\(error.localizedDescription)")))
      }
    }
  }

  func endCaptureSession(sessionId: String) throws {
    guard self.sessionId == sessionId else { return }
    cleanup()
  }
  func setSelectionLocked(locked: Bool) throws { selectionLocked = locked }

  func detectCaptureRegions(sessionId: String, displayId: String,
      completion: @escaping (Result<[CaptureRegion], Error>) -> Void) {
    let frame: FrozenDisplay
    do { frame = try frameFor(sessionId, displayId) }
    catch { completion(.failure(error)); return }
    if let cached = regionCache[displayId] { completion(.success(cached)); return }
    if regionWaiters[displayId] != nil {
      regionWaiters[displayId]?.append(completion); return
    }
    regionWaiters[displayId] = [completion]
    let detector = CaptureRegionDetector()
    regionRequests[displayId] = detector
    let image = frame.image
    let size = CGSize(width: frame.descriptor.logicalWidth, height: frame.descriptor.logicalHeight)
    let windows = frame.descriptor.regions ?? []
    regionQueue.async { [weak self] in
      // Vision analyzes the frozen native image. No screenshot bytes or text
      // content pass through the bridge, and the editor remains interactive.
      var regions = windows
      do {
        regions += try detector.detect(image: image, size: size).map {
          CaptureRegion(x: $0.rect.minX, y: $0.rect.minY, width: $0.rect.width,
            height: $0.rect.height, kind: $0.kind)
        }
      } catch {
        // Recognition failure must not block manual capture or window snapping.
      }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.sessionId == sessionId else { return }
        self.regionCache[displayId] = regions
        self.regionRequests.removeValue(forKey: displayId)
        let callbacks = self.regionWaiters.removeValue(forKey: displayId) ?? []
        callbacks.forEach { $0(.success(regions)) }
      }
    }
  }

  func showOverlays() {
    guard let window else { return }
    previousFrame = window.frame
    previousStyle = window.styleMask
    for frame in frames.values {
      let background = NSWindow(contentRect: frame.screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
      background.isReleasedWhenClosed = false
      background.level = .screenSaver
      background.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      background.ignoresMouseEvents = true
      let imageView = NSImageView(frame: NSRect(origin: .zero, size: frame.screen.frame.size))
      imageView.image = NSImage(cgImage: frame.image, size: frame.screen.frame.size)
      imageView.imageScaling = .scaleAxesIndependently
      background.contentView = imageView
      background.orderFrontRegardless()
      frozenWindows.append(background)
    }
    window.styleMask = [.borderless]
    window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.hasShadow = false
    moveToActiveDisplay()
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    mouseTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
      guard let self, !self.selectionLocked,
            let next = self.frames.first(where: { $0.value.screen.frame.contains(NSEvent.mouseLocation) })?.key,
            next != self.activeDisplayId else { return }
      self.activeDisplayId = next
      self.moveToActiveDisplay()
      self.events.onActiveDisplayChanged(displayId: next) { _ in }
    }
  }
  func moveToActiveDisplay() {
    if let frame = frames[activeDisplayId] { window?.setFrame(frame.screen.frame, display: true) }
  }
  func cleanup() {
    regionRequests.values.forEach { $0.cancel() }
    regionRequests.removeAll(); regionCache.removeAll()
    let callbacks = regionWaiters.values.flatMap { $0 }
    regionWaiters.removeAll()
    callbacks.forEach { $0(.failure(failure("expired-session", "截图会话已结束。"))) }
    mouseTimer?.invalidate(); mouseTimer = nil
    // Hide the editor before restoring its dashboard geometry and Flutter route.
    window?.orderOut(nil)
    frozenWindows.forEach { $0.close() }; frozenWindows.removeAll()
    if let style = previousStyle { window?.styleMask = style }
    if let frame = previousFrame { window?.setFrame(frame, display: true) }
    window?.level = .normal
    window?.collectionBehavior = [.managed]
    window?.hasShadow = true
    if restoreMainAfterCapture {
      window?.makeKeyAndOrderFront(nil)
    } else if captureFromHotkey && NSApp.isActive,
              let previous = previousApplication,
              previous.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !previous.isTerminated {
      previous.activate(options: [])
    }
    restoreMainAfterCapture = false; captureFromHotkey = false; previousApplication = nil
    previousStyle = nil; previousFrame = nil
    for frame in frames.values { registrar.textures.unregisterTexture(frame.textureId) }
    for (_, id) in privacyTextures.values { registrar.textures.unregisterTexture(id) }
    privacyTextures.removeAll()
    frames.removeAll(); sessionId = nil; selectionLocked = false
  }

  func frameFor(_ session: String, _ display: String) throws -> FrozenDisplay {
    guard session == sessionId, let frame = frames[display] else {
      throw failure("expired-session", "截图会话已结束，请重新截图。")
    }
    return frame
  }
  func samplePixelPatch(sessionId: String, displayId: String, logicalX: Double, logicalY: Double, radius: Int64) throws -> PixelPatch {
    let frame = try frameFor(sessionId, displayId)
    guard logicalX.isFinite, logicalY.isFinite, (0...16).contains(radius) else {
      throw failure("invalid-pixel", "无效的像素坐标。")
    }
    let buffer = frame.texture.buffer
    let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
    let x = Int(min(Double(width - 1), max(0, logicalX * frame.descriptor.devicePixelRatio)))
    let y = Int(min(Double(height - 1), max(0, logicalY * frame.descriptor.devicePixelRatio)))
    let r = Int(radius), side = r * 2 + 1
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else {
      throw failure("pixel-unavailable", "像素读取失败。")
    }
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    var bytes = [UInt8](); bytes.reserveCapacity(side * side * 4)
    for dy in -r...r { for dx in -r...r {
      let offset = min(height - 1, max(0, y + dy)) * stride + min(width - 1, max(0, x + dx)) * 4
      bytes.append(contentsOf: [base[offset + 2], base[offset + 1], base[offset], 255])
    } }
    let center = (r * side + r) * 4
    return PixelPatch(centerHex: String(format: "#%02X%02X%02X", bytes[center], bytes[center + 1], bytes[center + 2]),
      rgbaBytes: FlutterStandardTypedData(bytes: Data(bytes)), sideLength: Int64(side))
  }

  func exportAnnotatedImage(request: ExportRequest, completion: @escaping (Result<String?, Error>) -> Void) {
    do {
      let frame = try frameFor(request.sessionId, request.displayId)
      let rect = request.cropRectLogical
      let scale = frame.descriptor.devicePixelRatio
      guard rect.count == 4, rect.allSatisfy(\.isFinite),
            abs(scale - request.devicePixelRatio) < 0.001,
            rect[0] >= 0, rect[1] >= 0, rect[2] > 0, rect[3] > 0 else {
        throw failure("invalid-crop", "无效的截图范围。")
      }
      let crop = CGRect(x: (rect[0] * scale).rounded(), y: (rect[1] * scale).rounded(),
        width: (rect[2] * scale).rounded(), height: (rect[3] * scale).rounded())
      guard crop.maxX <= CGFloat(frame.image.width), crop.maxY <= CGFloat(frame.image.height),
            let source = frame.image.cropping(to: crop),
            let canvas = CGContext(data: nil, width: source.width, height: source.height,
              bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw failure("invalid-crop", "选区超出屏幕范围。")
      }
      let bounds = CGRect(x: 0, y: 0, width: source.width, height: source.height)
      canvas.draw(source, in: bounds)
      // Apply privacy filters to native pixels before any vector overlays.
      for region in request.redactions ?? [] {
        let r = CGRect(x: (region.x - rect[0]) * scale, y: (region.y - rect[1]) * scale,
          width: region.width * scale, height: region.height * scale).intersection(bounds).integral
        guard !r.isEmpty, let tile = source.cropping(to: r) else { continue }
        let ci = CIImage(cgImage: tile)
        let filtered = ci.clampedToExtent().applyingFilter(region.kind == "blur" ? "CIGaussianBlur" : "CIPixellate",
          parameters: region.kind == "blur" ? [kCIInputRadiusKey: 16 * scale] : [kCIInputScaleKey: 12 * scale]).cropped(to: ci.extent)
        guard let output = context.createCGImage(filtered, from: ci.extent) else { throw failure("filter-failed", "隐私滤镜处理失败，已中止导出。") }
        canvas.draw(output, in: CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height))
      }
      if let data = request.annotationOverlayPng?.data {
        guard let provider = CGDataProvider(data: data as CFData),
              let overlay = CGImage(pngDataProviderSource: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent),
              overlay.width == source.width, overlay.height == source.height else {
          throw failure("overlay-size", "标注层与原图的像素尺寸不一致。")
        }
        canvas.draw(overlay, in: bounds)
      }
      guard let merged = canvas.makeImage(),
            let png = NSBitmapImageRep(cgImage: merged).representation(using: .png, properties: [:]) else {
        throw failure("export-failed", "PNG 编码失败。")
      }
      if let saved = try KachaPreferences.autoSave(png, extension: "png") {
        if request.copyToClipboard { copy(png) }
        completion(.success(saved.path)); return
      }
      if request.saveToFile {
        let panel = NSSavePanel()
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Kacha-\(Int(Date().timeIntervalSince1970)).png"
        frozenWindows.forEach { $0.orderOut(nil) }; window?.orderOut(nil)
        panel.begin { [weak self] response in
          guard let self else { return }
          defer {
            self.frozenWindows.forEach { $0.orderFrontRegardless() }
            self.window?.makeKeyAndOrderFront(nil)
          }
          guard response == .OK, let url = panel.url else { completion(.success(nil)); return }
          do {
            try png.write(to: url, options: .atomic)
            if request.copyToClipboard { self.copy(png) }
            completion(.success(url.path))
          } catch { completion(.failure(error)) }
        }
      } else {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Kacha", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(UUID().uuidString).png")
        try png.write(to: url, options: .atomic)
        if request.copyToClipboard { copy(png) }
        completion(.success(url.path))
      }
    } catch { completion(.failure(error)) }
  }
  func copy(_ png: Data) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setData(png, forType: .png)
  }
  func recognizeTextFromFile(imagePath: String, completion: @escaping (Result<String, Error>) -> Void) {
    Task {
      do {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier: "zh-Hans"), Locale.Language(identifier: "en-US")]
        let observations = try await request.perform(on: URL(fileURLWithPath: imagePath))
        let text = observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        await MainActor.run { completion(.success(text)) }
      } catch { await MainActor.run { completion(.failure(error)) } }
    }
  }
  func createPinWindow(imagePath: String, devicePixelRatio: Double) throws {
    guard devicePixelRatio.isFinite, devicePixelRatio > 0, let image = NSImage(contentsOfFile: imagePath) else {
      throw failure("invalid-image", "无法打开贴图。")
    }
    let rep = image.representations.first!
    let size = NSSize(width: Double(rep.pixelsWide) / devicePixelRatio, height: Double(rep.pixelsHigh) / devicePixelRatio)
    let panel = NSPanel(contentRect: NSRect(origin: NSEvent.mouseLocation, size: size),
      styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: false)
    CaptureToolStyle.apply(to: panel)
    panel.title = "Kacha · 贴图"
    panel.isReleasedWhenClosed = false
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.isMovableByWindowBackground = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let view = PinImageView(frame: NSRect(origin: .zero, size: size))
    view.imagePath = imagePath; view.plugin = self
    view.image = image; view.imageScaling = .scaleProportionallyUpOrDown
    panel.contentView = view; panel.delegate = self
    pins.append(panel); panel.orderFrontRegardless()
  }
  public func windowWillClose(_ notification: Notification) {
    if let window = notification.object as? NSWindow { pins.removeAll { $0 === window } }
  }
  func failure(_ code: String, _ message: String) -> PigeonError {
    PigeonError(code: code, message: message, details: nil)
  }
  func installMenuAndHotkey() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "Kacha 咔嚓")
    let menu = NSMenu()
    let capture = NSMenuItem(title: "截取屏幕", action: #selector(triggerCapture), keyEquivalent: "")
    capture.target = self; menu.addItem(capture)
    let show = NSMenuItem(title: "打开 Kacha", action: #selector(showMain), keyEquivalent: "")
    show.target = self; menu.addItem(show)
    menu.addItem(.separator())
    menu.addItem(withTitle: "退出 Kacha", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    item.menu = menu; statusItem = item
    var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    // Use the dispatcher for an AppKit/Flutter process and validate ownership;
    // other Carbon handlers must still receive events that are not ours.
    let target = GetEventDispatcherTarget()
    let installStatus = InstallEventHandler(target, { _, event, data in
      guard let event, let data else { return OSStatus(eventNotHandledErr) }
      var id = EventHotKeyID()
      let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
        EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
      guard status == noErr, id.signature == 0x4B414348, id.id == 1 else {
        return OSStatus(eventNotHandledErr)
      }
      let plugin = Unmanaged<NativeCaptureKitPlugin>.fromOpaque(data).takeUnretainedValue()
      // Leave the Carbon callback before dispatching through Flutter's messenger.
      DispatchQueue.main.async { [weak plugin] in plugin?.triggerCapture() }
      return noErr
    }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &hotKeyHandler)
    guard installStatus == noErr else {
      hotkeyLogger.error("Hotkey handler installation failed: \(installStatus)")
      capture.title = "截取屏幕（快捷键不可用）"
      return
    }
    let id = EventHotKeyID(signature: 0x4B414348, id: 1)
    // Non-exclusive registration can succeed while an exclusive owner suppresses
    // every event. Exclusive registration surfaces the conflict instead.
    for (modifiers, label) in [(UInt32(cmdKey | shiftKey), "⌘ ⇧ A"),
                              (UInt32(controlKey | optionKey), "⌃ ⌥ A")] {
      let status = RegisterEventHotKey(UInt32(kVK_ANSI_A), modifiers, id, target,
        OptionBits(kEventHotKeyExclusive), &hotKey)
      if status == noErr {
        shortcutLabel = label
        capture.title = "截取屏幕（\(label)）"
        hotkeyLogger.notice("Registered capture shortcut: \(label, privacy: .public)")
        break
      }
      hotkeyLogger.notice("Shortcut \(label, privacy: .public) unavailable: \(status)")
    }
    if shortcutLabel == nil { capture.title = "截取屏幕（快捷键被占用）" }
    if let chosen = UserDefaults.standard.string(forKey: "captureShortcut") {
      try? configureShortcut(chosen)
    }
  }
  @objc private func triggerCapture() {
    guard !capturing, sessionId == nil, liveCapture == nil else { return }
    hotkeyLogger.notice("Capture shortcut received")
    guard !permissionReviewRequired, CGPreflightScreenCaptureAccess() else {
      showCaptureNotice("尚未授权屏幕录制，请从菜单栏打开 Kacha 完成授权。")
      return
    }
    events.onGlobalHotkeyTriggered { [weak self] result in
      if case .failure = result {
        self?.showCaptureNotice("截图暂不可用，请从菜单栏重新打开 Kacha 后重试。")
      }
    }
  }

  // Passive feedback: no activation, key window, dashboard, or permission prompt.
  func showCaptureNotice(_ message: String) {
    dismissNotice?.cancel()
    noticePanel?.close()
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
    let size = NSSize(width: 430, height: 64)
    let panel = NSPanel(contentRect: NSRect(x: screen.visibleFrame.midX - size.width / 2,
      y: screen.visibleFrame.maxY - size.height - 24, width: size.width, height: size.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false
    panel.level = .floating
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.hidesOnDeactivate = false
    panel.ignoresMouseEvents = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    let background = NSView(frame: NSRect(origin: .zero, size: size))
    background.appearance = NSAppearance(named: .darkAqua)
    background.wantsLayer = true
    background.layer?.cornerRadius = CaptureToolStyle.radius
    background.layer?.backgroundColor = CaptureToolStyle.surface.cgColor
    let label = NSTextField(wrappingLabelWithString: message)
    label.frame = NSRect(x: 18, y: 13, width: size.width - 36, height: 38)
    label.font = .systemFont(ofSize: 13)
    label.textColor = CaptureToolStyle.text
    background.addSubview(label)
    panel.contentView = background
    noticePanel = panel
    panel.orderFrontRegardless()
    let dismissal = DispatchWorkItem { [weak self, weak panel] in
      panel?.close()
      if self?.noticePanel === panel { self?.noticePanel = nil }
    }
    dismissNotice = dismissal
    DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: dismissal)
  }
  @objc func showMain() { window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
}
