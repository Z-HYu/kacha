import Cocoa
import ApplicationServices

final class CaptureModePanel: NSPanel {
  var dismiss: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { dismiss?() }
}

extension NativeCaptureKitPlugin {
  func showCaptureToolbar() throws {
    guard !capturing, sessionId == nil, liveCapture == nil else { return }
    if modePanel != nil { closeCaptureToolbar(); return }
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
    toolbarApplication = NSWorkspace.shared.frontmostApplication
    let size = NSSize(width: 640, height: 104)
    let panel = CaptureModePanel(contentRect: NSRect(x: screen.visibleFrame.midX - size.width / 2,
      y: screen.visibleFrame.maxY - size.height - 32, width: size.width, height: size.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.isReleasedWhenClosed = false; panel.isOpaque = false; panel.backgroundColor = .clear
    panel.level = .statusBar; panel.hidesOnDeactivate = false; panel.hasShadow = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.setAccessibilityLabel("Kacha 截图方式工具栏")
    panel.dismiss = { [weak self] in self?.closeCaptureToolbar() }
    let view = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
    view.material = .hudWindow; view.state = .active; view.wantsLayer = true; view.layer?.cornerRadius = 18
    let title = NSTextField(labelWithString: "选择截图方式")
    title.frame = NSRect(x: 18, y: 74, width: 200, height: 20); view.addSubview(title)
    let choices = [("区域截图", "copy"), ("自动长截图", "scroll"), ("录屏 MP4", "mp4"), ("动图 GIF", "gif"), ("提取文字", "ocr")]
    for (index, choice) in choices.enumerated() {
      let button = NSButton(title: choice.0, target: self, action: #selector(selectCaptureMode(_:)))
      button.identifier = NSUserInterfaceItemIdentifier(choice.1)
      button.bezelStyle = .rounded; button.frame = NSRect(x: 16 + index * 124, y: 18, width: 116, height: 40)
      view.addSubview(button)
    }
    let close = NSButton(title: "关闭", target: self, action: #selector(dismissCaptureToolbar))
    close.keyEquivalent = "\u{1b}"; close.frame = NSRect(x: 570, y: 70, width: 54, height: 26); view.addSubview(close)
    if permissionReviewRequired || !CGPreflightScreenCaptureAccess() {
      let permission = NSButton(title: "开启屏幕权限", target: self, action: #selector(toolbarScreenPermission))
      permission.frame = NSRect(x: 440, y: 70, width: 125, height: 26); view.addSubview(permission)
    }
    panel.contentView = view; modePanel = panel; panel.makeKeyAndOrderFront(nil)
  }
  @objc func dismissCaptureToolbar() { closeCaptureToolbar() }
  @objc func toolbarScreenPermission() { closeCaptureToolbar(); try? openScreenCaptureSettings() }
  func closeCaptureToolbar() { modePanel?.close(); modePanel = nil }
  @objc func selectCaptureMode(_ sender: NSButton) {
    guard let mode = sender.identifier?.rawValue else { return }
    guard !permissionReviewRequired, CGPreflightScreenCaptureAccess() else {
      showCaptureNotice("请点击工具栏上的“开启屏幕权限”，授权后再选择截图方式。"); return
    }
    closeCaptureToolbar()
    events.onCaptureModeSelected(mode: mode) { [weak self] result in
      if case .failure = result { self?.showCaptureNotice("无法开始截图，请重试。") }
    }
  }
  func requestAutoScrollAccess() throws -> Bool {
    if CGPreflightPostEventAccess() { return true }
    _ = CGRequestPostEventAccess()
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    return CGPreflightPostEventAccess()
  }
}
