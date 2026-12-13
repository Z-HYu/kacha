import Cocoa
import Carbon
import FlutterMacOS
import ServiceManagement
import UniformTypeIdentifiers
import CoreImage

extension NativeCaptureKitPlugin {
  /// Applies privacy redaction using surrounding context pixels so blur edges
  /// stay clean without smearing boundary text or turning into a flat gray slab.
  func applyPrivacyFilter(to base: CIImage, rect: CGRect, kind: String, scale: Double) -> CIImage {
    let parts = kind.split(separator: ":")
    let mode = parts.first.map(String.init) ?? kind
    let customStrength = parts.count > 1 ? Double(parts[1]) : nil

    if mode == "blur" {
      let radius = (customStrength ?? 10.0) * scale
      let pad = ceil(radius * 3.0)
      let padded = rect.insetBy(dx: -pad, dy: -pad)
      return base.clampedToExtent()
        .cropped(to: padded)
        .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
        .cropped(to: rect)
    }
    let blockScale = (customStrength ?? 12.0) * scale
    let pad = ceil(blockScale * 2.0)
    return base.clampedToExtent()
      .cropped(to: rect.insetBy(dx: -pad, dy: -pad))
      .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: blockScale])
      .cropped(to: rect)
  }

  func renderRedactedPreview(sessionId: String, displayId: String, redactions: [CaptureRegion]) throws -> Int64 {
    let frame = try frameFor(sessionId, displayId), scale = frame.descriptor.devicePixelRatio
    guard redactions.count <= 1000 else { throw failure("too-many-filters", "隐私滤镜数量超出限制。") }
    let baseImage = CIImage(cgImage: frame.image)
    var image = baseImage
    for region in redactions {
      guard [region.x,region.y,region.width,region.height].allSatisfy(\.isFinite), region.width > 0, region.height > 0 else { throw failure("invalid-filter", "滤镜区域无效。") }
      let rect = CGRect(x: region.x * scale, y: Double(frame.image.height) - (region.y + region.height) * scale,
        width: region.width * scale, height: region.height * scale).intersection(baseImage.extent)
      guard !rect.isEmpty else { continue }
      let filtered = applyPrivacyFilter(to: baseImage, rect: rect, kind: region.kind, scale: scale)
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
        for key in ["autoSave", "aiEndpoint", "aiModel", "language"] { if let value = values[key] { UserDefaults.standard.set(value, forKey: key) } }
        if let value = values["shortcut"] as? String { try configureShortcut(value) }
        if let value = values["launchAtLogin"] as? Bool {
          let status = SMAppService.mainApp.status
          if value && status != .enabled { try SMAppService.mainApp.register() }
          else if !value && (status == .enabled || status == .requiresApproval) { try await SMAppService.mainApp.unregister() }
        }
        completion(.success(try getPreferences()))
      } catch { completion(.failure(error)) }
    }
  }
  static let macKeyCodes: [String: (UInt32, String)] = [
    "A": (UInt32(kVK_ANSI_A), "A"), "B": (UInt32(kVK_ANSI_B), "B"),
    "C": (UInt32(kVK_ANSI_C), "C"), "D": (UInt32(kVK_ANSI_D), "D"),
    "E": (UInt32(kVK_ANSI_E), "E"), "F": (UInt32(kVK_ANSI_F), "F"),
    "G": (UInt32(kVK_ANSI_G), "G"), "H": (UInt32(kVK_ANSI_H), "H"),
    "I": (UInt32(kVK_ANSI_I), "I"), "J": (UInt32(kVK_ANSI_J), "J"),
    "K": (UInt32(kVK_ANSI_K), "K"), "L": (UInt32(kVK_ANSI_L), "L"),
    "M": (UInt32(kVK_ANSI_M), "M"), "N": (UInt32(kVK_ANSI_N), "N"),
    "O": (UInt32(kVK_ANSI_O), "O"), "P": (UInt32(kVK_ANSI_P), "P"),
    "Q": (UInt32(kVK_ANSI_Q), "Q"), "R": (UInt32(kVK_ANSI_R), "R"),
    "S": (UInt32(kVK_ANSI_S), "S"), "T": (UInt32(kVK_ANSI_T), "T"),
    "U": (UInt32(kVK_ANSI_U), "U"), "V": (UInt32(kVK_ANSI_V), "V"),
    "W": (UInt32(kVK_ANSI_W), "W"), "X": (UInt32(kVK_ANSI_X), "X"),
    "Y": (UInt32(kVK_ANSI_Y), "Y"), "Z": (UInt32(kVK_ANSI_Z), "Z"),
    "0": (UInt32(kVK_ANSI_0), "0"), "1": (UInt32(kVK_ANSI_1), "1"),
    "2": (UInt32(kVK_ANSI_2), "2"), "3": (UInt32(kVK_ANSI_3), "3"),
    "4": (UInt32(kVK_ANSI_4), "4"), "5": (UInt32(kVK_ANSI_5), "5"),
    "6": (UInt32(kVK_ANSI_6), "6"), "7": (UInt32(kVK_ANSI_7), "7"),
    "8": (UInt32(kVK_ANSI_8), "8"), "9": (UInt32(kVK_ANSI_9), "9"),
    "F1": (UInt32(kVK_F1), "F1"), "F2": (UInt32(kVK_F2), "F2"),
    "F3": (UInt32(kVK_F3), "F3"), "F4": (UInt32(kVK_F4), "F4"),
    "F5": (UInt32(kVK_F5), "F5"), "F6": (UInt32(kVK_F6), "F6"),
    "F7": (UInt32(kVK_F7), "F7"), "F8": (UInt32(kVK_F8), "F8"),
    "F9": (UInt32(kVK_F9), "F9"), "F10": (UInt32(kVK_F10), "F10"),
    "F11": (UInt32(kVK_F11), "F11"), "F12": (UInt32(kVK_F12), "F12"),
    "SPACE": (UInt32(kVK_Space), "Space"),
    "MINUS": (UInt32(kVK_ANSI_Minus), "-"),
    "EQUAL": (UInt32(kVK_ANSI_Equal), "="),
    "BRACKETLEFT": (UInt32(kVK_ANSI_LeftBracket), "["),
    "BRACKETRIGHT": (UInt32(kVK_ANSI_RightBracket), "]"),
    "SEMICOLON": (UInt32(kVK_ANSI_Semicolon), ";"),
    "QUOTE": (UInt32(kVK_ANSI_Quote), "'"),
    "COMMA": (UInt32(kVK_ANSI_Comma), ","),
    "PERIOD": (UInt32(kVK_ANSI_Period), "."),
    "SLASH": (UInt32(kVK_ANSI_Slash), "/"),
    "BACKQUOTE": (UInt32(kVK_ANSI_Grave), "`"),
    "BACKSLASH": (UInt32(kVK_ANSI_Backslash), "\\"),
  ]

  func parseShortcut(_ name: String) -> (UInt32, UInt32, String)? {
    let normalized: String
    switch name {
    case "cmdShiftA": normalized = "cmd+shift+A"
    case "ctrlAltA": normalized = "ctrl+alt+A"
    case "cmdShiftX": normalized = "cmd+shift+X"
    default: normalized = name
    }
    let parts = normalized.split(separator: "+").map { String($0).trimmingCharacters(in: .whitespaces) }
    guard let keyPart = parts.last, !keyPart.isEmpty else { return nil }
    let keyUpper = keyPart.uppercased()
    guard let (keyCode, keyLabel) = Self.macKeyCodes[keyUpper] else { return nil }
    let isFunctionKey = keyUpper.hasPrefix("F") && keyUpper.count >= 2 && Int(keyUpper.dropFirst()) != nil

    var mods: UInt32 = 0
    var hasPrimaryMod = false
    for mod in parts.dropLast() {
      switch mod.lowercased() {
      case "cmd", "meta", "command":
        mods |= UInt32(cmdKey); hasPrimaryMod = true
      case "ctrl", "control":
        mods |= UInt32(controlKey); hasPrimaryMod = true
      case "alt", "opt", "option":
        mods |= UInt32(optionKey); hasPrimaryMod = true
      case "shift":
        mods |= UInt32(shiftKey)
      default:
        return nil
      }
    }
    guard hasPrimaryMod || isFunctionKey else { return nil }

    var symbols: [String] = []
    if (mods & UInt32(controlKey)) != 0 { symbols.append("⌃") }
    if (mods & UInt32(optionKey)) != 0 { symbols.append("⌥") }
    if (mods & UInt32(shiftKey)) != 0 { symbols.append("⇧") }
    if (mods & UInt32(cmdKey)) != 0 { symbols.append("⌘") }
    symbols.append(keyLabel)
    return (keyCode, mods, symbols.joined(separator: " "))
  }

  func configureShortcut(_ name: String) throws {
    guard let (key, mods, label) = parseShortcut(name) else {
      throw failure("invalid-shortcut", "不支持的快捷键组合，请包含 ⌘ / ⌃ / ⌥ 或使用 F1–F12 功能键。")
    }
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
        guard let self else { return }
        if config.mode == "scroll" {
          self.liveLabel?.stringValue = "长截图 · \(height) px"
          self.livePreviewHeightLabel?.stringValue = "\(height) px"
        }
        self.events.onLiveCaptureProgress(mode: config.mode, height: Int64(height), seconds: seconds, message: message) { _ in }
      }
      live.preview = { [weak self] image in
        guard let self else { return }
        self.livePreview?.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        self.livePreviewPanel?.orderFrontRegardless()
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
          liveDoneButton?.isEnabled = true
          liveCancelButton?.isEnabled = true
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

  /// Compact floating pill toolbar for scroll/recording, with scaled scroll preview
  /// docked neatly at the bottom-right underneath the toolbar.
  func showLiveControls(rect: CGRect, screen: NSScreen, mode: String) {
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

    let vf = screen.visibleFrame
    let barW: CGFloat = 376, barH: CGFloat = 46
    let barX = min(max(vf.minX + 12, rect.maxX - barW), vf.maxX - barW - 12)
    // Place toolbar above or below the selection; for scroll leave room below-right for preview.
    let preferredAbove = rect.maxY + 10
    let preferredBelow = rect.minY - barH - 10
    let barY: CGFloat
    if mode == "scroll" {
      if preferredAbove + barH <= vf.maxY - 8 {
        barY = preferredAbove
      } else {
        barY = max(vf.minY + 188, preferredBelow)
      }
    } else if preferredBelow >= vf.minY + 8 {
      barY = preferredBelow
    } else if preferredAbove + barH <= vf.maxY - 8 {
      barY = preferredAbove
    } else {
      barY = vf.minY + 16
    }

    let panel = NSPanel(
      contentRect: CGRect(x: barX, y: barY, width: barW, height: barH),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.isReleasedWhenClosed = false
    panel.level = .statusBar
    panel.hidesOnDeactivate = false
    panel.isMovableByWindowBackground = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    let barRoot = NSView(frame: NSRect(x: 0, y: 0, width: barW, height: barH))
    barRoot.appearance = NSAppearance(named: .darkAqua)
    barRoot.wantsLayer = true
    barRoot.layer?.cornerRadius = CaptureToolStyle.radius
    barRoot.layer?.backgroundColor = CaptureToolStyle.surface.withAlphaComponent(0.96).cgColor
    barRoot.layer?.borderWidth = 1
    barRoot.layer?.borderColor = NSColor(srgbRed: 64/255, green: 80/255, blue: 71/255, alpha: 1).cgColor

    let dot = NSView(frame: NSRect(x: 14, y: (barH - 8) / 2, width: 8, height: 8))
    dot.wantsLayer = true
    dot.layer?.cornerRadius = 4
    dot.layer?.backgroundColor = (mode == "scroll"
      ? CaptureToolStyle.accent
      : NSColor(srgbRed: 255/255, green: 90/255, blue: 82/255, alpha: 1)).cgColor
    barRoot.addSubview(dot)

    let label = NSTextField(labelWithString: mode == "scroll" ? "正在自动长截图…" : "\(mode.uppercased()) · 00:00")
    label.frame = CGRect(x: 28, y: 13, width: 194, height: 20)
    label.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    label.textColor = CaptureToolStyle.text
    label.lineBreakMode = .byTruncatingTail
    barRoot.addSubview(label); liveLabel = label

    let done = NSButton(title: mode == "scroll" ? "完成编辑" : "完成", target: self, action: #selector(saveLive))
    CaptureToolStyle.apply(to: done, primary: true)
    done.isEnabled = false
    done.frame = CGRect(x: 226, y: 8, width: 82, height: 30)
    barRoot.addSubview(done); liveDoneButton = done

    let cancel = NSButton(title: "取消", target: self, action: #selector(cancelLive))
    CaptureToolStyle.apply(to: cancel)
    cancel.isEnabled = false
    cancel.frame = CGRect(x: 314, y: 8, width: 52, height: 30)
    barRoot.addSubview(cancel); liveCancelButton = cancel

    panel.contentView = barRoot
    panel.orderFrontRegardless()
    liveWindows.append(panel)

    // Scaled preview docked right below the toolbar on the right side (scroll mode).
    if mode == "scroll" {
      let previewW: CGFloat = 148, previewH: CGFloat = 176
      let px = panel.frame.maxX - previewW
      var py = panel.frame.minY - previewH - 6
      if py < vf.minY + 8 {
        py = panel.frame.maxY + 6
      }
      let previewPanel = NSPanel(
        contentRect: CGRect(x: px, y: py, width: previewW, height: previewH),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
      )
      previewPanel.isReleasedWhenClosed = false
      previewPanel.level = .statusBar
      previewPanel.hidesOnDeactivate = false
      previewPanel.ignoresMouseEvents = true
      previewPanel.isOpaque = false
      previewPanel.backgroundColor = .clear
      previewPanel.hasShadow = true
      previewPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

      let box = NSView(frame: NSRect(x: 0, y: 0, width: previewW, height: previewH))
      box.appearance = NSAppearance(named: .darkAqua)
      box.wantsLayer = true
      box.layer?.cornerRadius = 10
      box.layer?.masksToBounds = true
      box.layer?.backgroundColor = CaptureToolStyle.surface.withAlphaComponent(0.95).cgColor
      box.layer?.borderWidth = 1
      box.layer?.borderColor = NSColor(srgbRed: 64/255, green: 80/255, blue: 71/255, alpha: 1).cgColor

      let imageView = NSImageView(frame: NSRect(x: 6, y: 24, width: previewW - 12, height: previewH - 30))
      imageView.imageScaling = .scaleProportionallyUpOrDown
      box.addSubview(imageView); livePreview = imageView

      let badge = NSTextField(labelWithString: "实时预览")
      badge.alignment = .center
      badge.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .medium)
      badge.textColor = CaptureToolStyle.secondary
      badge.frame = NSRect(x: 6, y: 5, width: previewW - 12, height: 15)
      box.addSubview(badge); livePreviewHeightLabel = badge

      previewPanel.contentView = box
      panel.addChildWindow(previewPanel, ordered: .above)
      livePreviewPanel = previewPanel
      liveWindows.append(previewPanel)
    }

    if mode == "mp4" || mode == "mov" || mode == "gif" {
      let began = Date()
      liveTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
        let sec = Int(Date().timeIntervalSince(began))
        let clock = String(format: "%02d:%02d", sec / 60, sec % 60)
        self?.liveLabel?.stringValue = mode == "gif"
          ? "GIF · \(clock) / 60s"
          : "\(mode.uppercased()) · \(clock)"
      }
    }
  }

  func closeLiveControls() {
    automaticScroll?.stop(); automaticScroll = nil
    liveTimer?.invalidate(); liveTimer = nil
    livePreviewPanel = nil; livePreviewHeightLabel = nil
    liveDoneButton = nil; liveCancelButton = nil
    liveWindows.forEach { $0.close() }; liveWindows.removeAll(); liveLabel = nil; livePreview = nil
  }
  @objc func cancelLive() { finishLiveCapture(cancel: true) { _ in } }
  @objc func saveLive() {
    finishLiveCapture(cancel: false) { _ in }
  }
  func finishLiveCapture(cancel: Bool, completion: @escaping (Result<String?, Error>) -> Void) {
    guard let live = liveCapture, !finishingLive else { completion(.failure(failure("not-recording", "没有可结束的录制。"))); return }
    finishingLive = true; liveLabel?.stringValue = live.mode == "scroll" ? "正在合成…" : "正在保存…"
    automaticScroll?.stop()
    Task { @MainActor in
      do {
        let url = try await live.finish(cancel: cancel)
        liveCapture = nil; finishingLive = false; closeLiveControls()
        guard let url else {
          events.onLiveCaptureCompleted(path: "", mode: live.mode) { _ in }
          completion(.success(nil)); return
        }
        // Scroll capture goes straight into the standard Kacha editor (copy/annotate/save),
        // without popping up a mandatory save dialog.
        if live.mode == "scroll" {
          events.onLiveCaptureCompleted(path: url.path, mode: live.mode) { _ in }
          completion(.success(url.path))
          return
        }
        // Recordings honor auto-save when enabled; otherwise ask where to save.
        if let data = try? Data(contentsOf: url, options: .mappedIfSafe),
           let saved = try? KachaPreferences.autoSave(data, extension: url.pathExtension) {
          try? FileManager.default.removeItem(at: url)
          events.onLiveCaptureCompleted(path: saved.path, mode: live.mode) { _ in }
          completion(.success(saved.path))
          return
        }
        let panel = NSSavePanel(); panel.appearance = NSAppearance(named: .darkAqua)
        panel.allowedContentTypes = [UTType(filenameExtension: url.pathExtension) ?? .data]
        panel.nameFieldStringValue = "Kacha-\(Int(Date().timeIntervalSince1970)).\(url.pathExtension)"
        panel.begin { [weak self] response in
          do {
            var destination = url
            if response == .OK, let chosen = panel.url {
              let data = try Data(contentsOf: url, options: .mappedIfSafe)
              try data.write(to: chosen, options: .atomic); destination = chosen
              try? FileManager.default.removeItem(at: url)
            }
            self?.events.onLiveCaptureCompleted(path: destination.path, mode: live.mode) { _ in }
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
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else {
        throw failure("invalid-image", "无法编辑该图片。")
      }
      let vf = screen.visibleFrame
      // Keep tall scroll screenshots legible by scaling to fit width rather than squashing height.
      let scale = max(screen.backingScaleFactor, Double(cg.width) / (vf.width * 0.80))
      let logicalW = Double(cg.width) / scale
      let logicalH = Double(cg.height) / scale
      var buffer: CVPixelBuffer?
      CVPixelBufferCreate(kCFAllocatorDefault, cg.width, cg.height, kCVPixelFormatType_32BGRA,
        [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
      guard let buffer else { throw failure("memory", "无法分配图片编辑内存。") }
      context.render(CIImage(cgImage: cg), to: buffer)
      let texture = SnapshotTexture(buffer)
      let textureId = registrar.textures.register(texture)
      registrar.textures.textureFrameAvailable(textureId)
      let descriptor = DisplaySnapshot(displayId: "image", textureId: textureId, logicalX: 0, logicalY: 0,
        logicalWidth: logicalW, logicalHeight: logicalH, devicePixelRatio: scale, regions: [])
      frames["image"] = FrozenDisplay(screen: screen, texture: texture, textureId: textureId, image: cg, descriptor: descriptor)
      sessionId = UUID().uuidString; activeDisplayId = "image"; selectionLocked = true
      restoreMainAfterCapture = window?.isVisible == true
      previousFrame = window?.frame; previousStyle = window?.styleMask
      let winW = min(max(860, logicalW + 64), vf.width * 0.88)
      let winH = min(max(620, logicalH + 136), vf.height * 0.88)
      let winFrame = NSRect(x: vf.midX - winW / 2, y: vf.midY - winH / 2, width: winW, height: winH)
      window?.setFrame(winFrame, display: true)
      window?.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
      completion(.success(CaptureSession(sessionId: sessionId!, activeDisplayId: "image", displays: [descriptor])))
    } catch { completion(.failure(error)) }
  }
}

final class PinImageView: NSImageView {
  weak var plugin: NativeCaptureKitPlugin?
  var imagePath = ""
  var baseSize = NSSize.zero
  var zoom: CGFloat = 1.0

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    if event.clickCount == 2 {
      window?.close()
      return
    }
    super.mouseDown(with: event)
  }

  override func scrollWheel(with event: NSEvent) {
    guard let window, baseSize.width > 0, baseSize.height > 0 else { return }
    let delta = event.scrollingDeltaY
    guard abs(delta) > 0.01 else { return }
    let factor: CGFloat = event.hasPreciseScrollingDeltas ? (1 + delta * 0.004) : (delta > 0 ? 1.08 : 0.92)
    let nextZoom = min(4.0, max(0.25, zoom * factor))
    guard abs(nextZoom - zoom) > 0.002 else { return }
    zoom = nextZoom
    let old = window.frame
    let nextW = max(60, baseSize.width * zoom)
    let nextH = max(60, baseSize.height * zoom)
    let nextFrame = NSRect(
      x: old.midX - nextW / 2,
      y: old.midY - nextH / 2,
      width: nextW,
      height: nextH
    )
    window.setFrame(nextFrame, display: true)
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = NSMenu()
    for (title, action) in [
      ("复制图片", "copy"),
      ("保存图片…", "save"),
      ("提取文字", "ocr"),
      ("重新标注", "edit"),
      ("询问 AI", "ai"),
      ("重置大小", "reset-zoom"),
      ("关闭贴图", "close"),
    ] {
      let item = NSMenuItem(title: title, action: #selector(invoke(_:)), keyEquivalent: "")
      item.target = self; item.representedObject = action; menu.addItem(item)
    }
    return menu
  }

  @objc func invoke(_ item: NSMenuItem) {
    guard let action = item.representedObject as? String else { return }
    if action == "close" { window?.close(); return }
    if action == "reset-zoom", let window, baseSize.width > 0 {
      zoom = 1.0
      let old = window.frame
      window.setFrame(NSRect(x: old.midX - baseSize.width / 2, y: old.midY - baseSize.height / 2,
        width: baseSize.width, height: baseSize.height), display: true)
      return
    }
    if action == "copy" {
      try? plugin?.copyImageFile(path: imagePath)
      return
    }
    if action == "save" {
      let panel = NSSavePanel()
      panel.appearance = NSAppearance(named: .darkAqua)
      panel.allowedContentTypes = [.png]
      panel.nameFieldStringValue = "Kacha-pin-\(Int(Date().timeIntervalSince1970)).png"
      panel.begin { [imagePath] response in
        guard response == .OK, let dest = panel.url else { return }
        if let data = try? Data(contentsOf: URL(fileURLWithPath: imagePath)) {
          try? data.write(to: dest, options: .atomic)
        }
      }
      return
    }
    plugin?.showMain()
    plugin?.events.onPinAction(path: imagePath, action: action) { _ in }
  }
}
