import Cocoa
import Carbon
import FlutterMacOS
import ServiceManagement
import UniformTypeIdentifiers
import CoreImage

extension NativeCaptureKitPlugin {
  func renderRedactedPreview(sessionId: String, displayId: String, redactions: [CaptureRegion]) throws -> Int64 {
    let frame = try frameFor(sessionId, displayId), scale = frame.descriptor.devicePixelRatio
    guard redactions.count <= 1000 else { throw failure("too-many-filters", "隐私滤镜数量超出限制。") }
    var image = CIImage(cgImage: frame.image)
    for region in redactions {
      guard [region.x,region.y,region.width,region.height].allSatisfy(\.isFinite), region.width > 0, region.height > 0 else { throw failure("invalid-filter", "滤镜区域无效。") }
      let rect = CGRect(x: region.x * scale, y: Double(frame.image.height) - (region.y + region.height) * scale,
        width: region.width * scale, height: region.height * scale).intersection(image.extent)
      guard !rect.isEmpty else { continue }
      let tile = CIImage(cgImage: frame.image).cropped(to: rect)
      let filtered = tile.clampedToExtent().applyingFilter(region.kind == "blur" ? "CIGaussianBlur" : "CIPixellate",
        parameters: region.kind == "blur" ? [kCIInputRadiusKey: 16 * scale] : [kCIInputScaleKey: 12 * scale]).cropped(to: rect)
      image = filtered.composited(over: image)
    }
    var buffer: CVPixelBuffer?
    CVPixelBufferCreate(kCFAllocatorDefault, frame.image.width, frame.image.height, kCVPixelFormatType_32BGRA,
      [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
    guard let buffer else { throw failure("memory", "滤镜预览内存不足。") }
    context.render(image, to: buffer)
    let texture: SnapshotTexture, id: Int64
    if let previous = privacyTextures[displayId] { texture = previous.0; id = previous.1; texture.buffer = buffer }
    else { texture = SnapshotTexture(buffer); id = registrar.textures.register(texture); privacyTextures[displayId] = (texture, id) }
    registrar.textures.textureFrameAvailable(id); return id
  }
  func getPreferences() throws -> String { try KachaPreferences.json(shortcut: shortcutLabel) }
  func getAiKey() throws -> String { try KachaPreferences.key() }
  func setAiKey(key: String) throws { try KachaPreferences.setKey(key) }
  func revealFile(path: String) throws { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
  func updatePreferences(json: String, completion: @escaping (Result<String, Error>) -> Void) {
    Task { @MainActor in
      do {
        guard let data = json.data(using: .utf8), let values = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw failure("invalid-settings", "设置格式错误。") }
        if let value = values["shortcut"] as? String { try configureShortcut(value) }
        if let value = values["launchAtLogin"] as? Bool {
          if value && SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
          else if !value && SMAppService.mainApp.status != .notRegistered { try await SMAppService.mainApp.unregister() }
        }
        for key in ["autoSave", "aiEndpoint", "aiModel"] { if let value = values[key] { UserDefaults.standard.set(value, forKey: key) } }
        completion(.success(try getPreferences()))
      } catch { completion(.failure(error)) }
    }
  }
  func configureShortcut(_ name: String) throws {
    let choices: [String: (UInt32, UInt32, String)] = [
      "cmdShiftA": (UInt32(kVK_ANSI_A), UInt32(cmdKey | shiftKey), "⌘ ⇧ A"),
      "ctrlAltA": (UInt32(kVK_ANSI_A), UInt32(controlKey | optionKey), "⌃ ⌥ A"),
      "cmdShiftX": (UInt32(kVK_ANSI_X), UInt32(cmdKey | shiftKey), "⌘ ⇧ X")]
    guard let (key, mods, label) = choices[name] else { throw failure("invalid-shortcut", "不支持的快捷键。") }
    if shortcutLabel == label { UserDefaults.standard.set(name, forKey: "captureShortcut"); return }
    var next: EventHotKeyRef?
    let status = RegisterEventHotKey(key, mods, EventHotKeyID(signature: 0x4B414348, id: 1), GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &next)
    guard status == noErr else { throw failure("shortcut-conflict", "该快捷键已被其他应用占用，原快捷键保持有效。") }
    if let hotKey { UnregisterEventHotKey(hotKey) }; hotKey = next; shortcutLabel = label
    statusItem?.menu?.items.first?.title = "截取屏幕（\(label)）"
    UserDefaults.standard.set(name, forKey: "captureShortcut")
  }
  func pickAutoSaveFolder(completion: @escaping (Result<String?, Error>) -> Void) {
    let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false; panel.message = "选择截图自动保存文件夹"
    panel.begin { response in
      guard response == .OK, let url = panel.url else { completion(.success(nil)); return }
      do {
        let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: "autoSaveBookmark")
        UserDefaults.standard.set(url.path, forKey: "autoSavePath")
        completion(.success(url.path))
      } catch { completion(.failure(error)) }
    }
  }
  func startLiveCapture(config: LiveCaptureConfig, completion: @escaping (Result<Void, Error>) -> Void) {
    do {
      guard liveCapture == nil, ["scroll", "gif", "mp4", "mov"].contains(config.mode),
        [30, 60].contains(config.fps) else { throw failure("invalid-recording", "录制配置无效。") }
      let frame = try frameFor(config.sessionId, config.displayId)
      let r = config.rect
      guard r.count == 4, r.allSatisfy(\.isFinite), r[0] >= 0, r[1] >= 0, r[2] >= 32, r[3] >= 32,
        r[0] + r[2] <= frame.descriptor.logicalWidth, r[1] + r[3] <= frame.descriptor.logicalHeight,
        let displayID = UInt32(config.displayId) else { throw failure("invalid-crop", "录制选区至少需要 32 × 32 点，且位于显示器内。") }
      let rect = CGRect(x: r[0], y: r[1], width: r[2], height: r[3])
      let screenRect = CGRect(x: frame.screen.frame.minX + r[0], y: frame.screen.frame.maxY - r[1] - r[3], width: r[2], height: r[3])
      if config.mode == "scroll" {
        guard Bundle.main.object(forInfoDictionaryKey: "KachaDistribution") as? String == "desktop" else {
          throw failure("desktop-required", "自动滚动需要 Kacha 桌面版，请安装桌面版后重试。")
        }
        guard CGPreflightPostEventAccess() else {
          throw failure("auto-scroll-permission", "自动滚动需要辅助功能权限。")
        }
        let display = CGDisplayBounds(displayID)
        let point = CGPoint(x: display.minX + rect.midX, y: display.minY + rect.midY)
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let target = windows.first { item in
          guard item[kCGWindowLayer as String] as? Int == 0,
            item[kCGWindowOwnerPID as String] as? Int != Int(ProcessInfo.processInfo.processIdentifier),
            let bounds = item[kCGWindowBounds as String] as? [String: Any],
            let area = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
          return area.contains(point)
        }
        guard let target, let pid = target[kCGWindowOwnerPID as String] as? Int32,
          let number = target[kCGWindowNumber as String] as? UInt32,
          let bounds = target[kCGWindowBounds as String] as? [String: Any],
          let windowBounds = CGRect(dictionaryRepresentation: bounds as CFDictionary) else {
          throw failure("scroll-target", "请在可滚动窗口内部框选区域。")
        }
        automaticScroll = AutomaticScroll(point: point, pid: pid, windowID: number, windowBounds: windowBounds, viewportHeight: rect.height)
      }
      let live = try LiveCapture(mode: config.mode); liveCapture = live
      restoreMainAfterCapture = false
      cleanup()
      live.progress = { [weak self] height, seconds, message in
        self?.liveLabel?.stringValue = message
        self?.events.onLiveCaptureProgress(mode: config.mode, height: Int64(height), seconds: seconds, message: message) { _ in }
      }
      live.preview = { [weak self] image in
        self?.livePreview?.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
      }
      live.scrollObservation = { [weak self] height, mismatch in self?.automaticScroll?.observe(height: height, mismatch: mismatch) }
      automaticScroll?.finished = { [weak self] message in
        guard let self, !self.finishingLive else { return }
        self.liveLabel?.stringValue = message
        self.finishLiveCapture(cancel: false) { _ in }
      }
      live.interrupted = { [weak self] reason in
        guard let self, !self.finishingLive else { return }
        self.finishLiveCapture(cancel: true) { _ in }
        self.events.onCaptureInterrupted(reason: "录制已中断：\(reason)") { _ in }
      }
      Task { @MainActor in
        do {
          // The process must own an on-screen window when SCShareableContent is
          // queried, otherwise its application exclusion can be empty.
          showLiveControls(rect: screenRect, screen: frame.screen, mode: config.mode)
          try await live.start(displayID: displayID, rect: rect, scale: frame.descriptor.devicePixelRatio,
            fps: Int(config.fps), systemAudio: config.systemAudio, microphone: config.microphone)
          for view in liveWindows.last?.contentView?.subviews ?? [] {
            (view as? NSButton)?.isEnabled = true
          }
          events.onLiveCaptureProgress(mode: config.mode, height: 0, seconds: 0, message: "采集已开始") { _ in }
          automaticScroll?.start()
          completion(.success(()))
        } catch {
          try? await live.finish(cancel: true)
          liveCapture = nil; closeLiveControls()
          completion(.failure(error))
          events.onCaptureInterrupted(reason: error.localizedDescription) { _ in }
        }
      }
    } catch { completion(.failure(error)) }
  }
  func showLiveControls(rect: CGRect, screen: NSScreen, mode: String) {
    // Four separate, input-transparent borders keep the selected content fully interactive.
    for r in [CGRect(x: rect.minX - 2, y: rect.minY - 2, width: rect.width + 4, height: 2),
              CGRect(x: rect.minX - 2, y: rect.maxY, width: rect.width + 4, height: 2),
              CGRect(x: rect.minX - 2, y: rect.minY, width: 2, height: rect.height),
              CGRect(x: rect.maxX, y: rect.minY, width: 2, height: rect.height)] {
      let border = NSWindow(contentRect: r, styleMask: .borderless, backing: .buffered, defer: false)
      border.isReleasedWhenClosed = false; border.backgroundColor = CaptureToolStyle.accent
      border.level = .floating; border.ignoresMouseEvents = true
      border.setAccessibilityElement(false)
      border.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      border.orderFrontRegardless(); liveWindows.append(border)
    }
    let w: CGFloat = 560, h: CGFloat = mode == "scroll" ? 190 : 66
    let panel = NSPanel(contentRect: CGRect(x: min(max(screen.visibleFrame.minX, rect.minX), screen.visibleFrame.maxX - w),
      y: max(screen.visibleFrame.minY, rect.minY - h - 8), width: w, height: h),
      styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
    CaptureToolStyle.apply(to: panel)
    panel.title = mode == "scroll" ? "Kacha · 长截图" : "Kacha · \(mode.uppercased()) 录制"
    panel.isReleasedWhenClosed = false; panel.level = .statusBar; panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let label = NSTextField(labelWithString: mode == "scroll" ? "正在准备自动滚动…" : "录制中")
    label.frame = CGRect(x: 12, y: 22, width: 320, height: 22); label.font = .systemFont(ofSize: 13); label.textColor = CaptureToolStyle.text
    panel.contentView?.addSubview(label); liveLabel = label
    let done = NSButton(title: "完成保存", target: self, action: #selector(saveLive))
    CaptureToolStyle.apply(to: done, primary: true)
    done.isEnabled = false
    done.frame = CGRect(x: 334, y: 16, width: 100, height: 32); panel.contentView?.addSubview(done)
    let cancel = NSButton(title: "取消", target: self, action: #selector(cancelLive))
    CaptureToolStyle.apply(to: cancel)
    cancel.isEnabled = false
    cancel.frame = CGRect(x: 438, y: 16, width: 66, height: 32); panel.contentView?.addSubview(cancel)
    if mode == "scroll" {
      let preview = NSImageView(frame: CGRect(x: 12, y: 60, width: 128, height: 125))
      preview.imageScaling = .scaleProportionallyUpOrDown
      panel.contentView?.addSubview(preview); livePreview = preview
      let hint = NSTextField(wrappingLabelWithString: "正在自动滚动并拼接\n到达底部自动结束；随时可完成保存或取消。\n切换应用时停止。最多 30,000 像素高。")
      hint.textColor = CaptureToolStyle.secondary; hint.font = .systemFont(ofSize: 13)
      hint.frame = CGRect(x: 154, y: 68, width: 380, height: 104); panel.contentView?.addSubview(hint)
    }
    panel.makeKeyAndOrderFront(nil); liveWindows.append(panel)
    if mode == "mp4" || mode == "mov" {
      let began = Date()
      liveTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
        self?.liveLabel?.stringValue = "录制中 · \(Int(Date().timeIntervalSince(began))) 秒"
      }
    }
  }
  func closeLiveControls() {
    automaticScroll?.stop(); automaticScroll = nil
    liveTimer?.invalidate(); liveTimer = nil
    liveWindows.forEach { $0.close() }; liveWindows.removeAll(); liveLabel = nil; livePreview = nil
  }
  @objc func cancelLive() { finishLiveCapture(cancel: true) { _ in } }
  @objc func saveLive() {
    finishLiveCapture(cancel: false) { [weak self] result in
      if case .failure(let error) = result { self?.showCaptureNotice(error.localizedDescription) }
    }
  }
  func finishLiveCapture(cancel: Bool, completion: @escaping (Result<String?, Error>) -> Void) {
    guard let live = liveCapture, !finishingLive else { completion(.failure(failure("not-recording", "没有可结束的录制。"))); return }
    finishingLive = true; liveLabel?.stringValue = "正在保存…"
    let automaticReason = automaticScroll?.completionReason
    automaticScroll?.stop()
    Task { @MainActor in
      do {
        let url = try await live.finish(cancel: cancel)
        liveCapture = nil; finishingLive = false; closeLiveControls()
        guard let url else {
          events.onLiveCaptureCompleted(path: "", mode: live.mode) { _ in }
          completion(.success(nil)); return
        }
        let panel = NSSavePanel(); panel.appearance = NSAppearance(named: .darkAqua)
        panel.allowedContentTypes = [UTType(filenameExtension: url.pathExtension) ?? .data]
        if let automaticReason { panel.message = automaticReason }
        panel.nameFieldStringValue = "Kacha-\(Int(Date().timeIntervalSince1970)).\(url.pathExtension)"
        panel.begin { [weak self] response in
          do {
            var destination = url
            if response == .OK, let chosen = panel.url {
              // NSSavePanel grants access; replacing is explicitly confirmed by the panel.
              let data = try Data(contentsOf: url, options: .mappedIfSafe)
              try data.write(to: chosen, options: .atomic); destination = chosen
              try? FileManager.default.removeItem(at: url)
            }
            self?.events.onLiveCaptureCompleted(path: destination.path, mode: live.mode) { _ in }
            self?.showCaptureNotice(response == .OK ? "已保存 \(destination.lastPathComponent)" : "已保留临时文件，可在工作台打开")
            completion(.success(destination.path))
          } catch { completion(.failure(error)); self?.events.onCaptureInterrupted(reason: "保存失败，临时文件：\(url.path)") { _ in } }
        }
      } catch {
        liveCapture = nil; finishingLive = false; closeLiveControls()
        events.onCaptureInterrupted(reason: error.localizedDescription) { _ in }
        completion(.failure(error))
      }
    }
  }
  func editImage(imagePath: String, completion: @escaping (Result<CaptureSession, Error>) -> Void) {
    do {
      guard sessionId == nil, liveCapture == nil, let image = NSImage(contentsOfFile: imagePath),
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
        let screen = NSScreen.main else { throw failure("invalid-image", "无法编辑该图片。") }
      let scale = max(screen.backingScaleFactor, Double(cg.width) / screen.frame.width, Double(cg.height) / screen.frame.height)
      var buffer: CVPixelBuffer?
      CVPixelBufferCreate(kCFAllocatorDefault, cg.width, cg.height, kCVPixelFormatType_32BGRA,
        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
      guard let buffer else { throw failure("memory", "无法分配图片编辑内存。") }
      context.render(CIImage(cgImage: cg), to: buffer)
      let texture = SnapshotTexture(buffer)
      let textureId = registrar.textures.register(texture)
      let descriptor = DisplaySnapshot(displayId: "image", textureId: textureId, logicalX: 0, logicalY: 0,
        logicalWidth: Double(cg.width) / scale, logicalHeight: Double(cg.height) / scale, devicePixelRatio: scale, regions: [])
      frames["image"] = FrozenDisplay(screen: screen, texture: texture, textureId: textureId, image: cg, descriptor: descriptor)
      sessionId = UUID().uuidString; activeDisplayId = "image"; selectionLocked = true
      restoreMainAfterCapture = true; previousFrame = window?.frame; previousStyle = window?.styleMask
      window?.setContentSize(NSSize(width: descriptor.logicalWidth, height: descriptor.logicalHeight))
      window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
      completion(.success(CaptureSession(sessionId: sessionId!, activeDisplayId: "image", displays: [descriptor])))
    } catch { completion(.failure(error)) }
  }
}

final class PinImageView: NSImageView {
  weak var plugin: NativeCaptureKitPlugin?
  var imagePath = ""
  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = NSMenu()
    for (title, action) in [("复制图片", "copy"), ("提取文字", "ocr"), ("重新标注", "edit"), ("询问 AI", "ai"), ("关闭贴图", "close")] {
      let item = NSMenuItem(title: title, action: #selector(invoke(_:)), keyEquivalent: "")
      item.target = self; item.representedObject = action; menu.addItem(item)
    }
    return menu
  }
  @objc func invoke(_ item: NSMenuItem) {
    guard let action = item.representedObject as? String else { return }
    if action == "close" { window?.close(); return }
    if action == "copy", let image { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([image]); return }
    plugin?.showMain()
    plugin?.events.onPinAction(path: imagePath, action: action) { _ in }
  }
}
