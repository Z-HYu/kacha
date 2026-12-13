import Cocoa
import ApplicationServices

/// Draggable Kacha.app icon view so users can drag the exact running bundle
/// straight into macOS System Settings -> Privacy & Security lists.
final class DraggableAppIconView: NSView, NSDraggingSource {
  private let appURL = Bundle.main.bundleURL
  private var mouseDownEvent: NSEvent?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = 12
    layer?.backgroundColor = NSColor(srgbRed: 24/255, green: 32/255, blue: 27/255, alpha: 1).cgColor
    layer?.borderWidth = 1.2
    layer?.borderColor = CaptureToolStyle.accent.withAlphaComponent(0.55).cgColor

    let icon = NSWorkspace.shared.icon(forFile: appURL.path)
    icon.size = NSSize(width: 52, height: 52)
    let imageView = NSImageView(frame: NSRect(x: (frameRect.width - 52) / 2, y: 42, width: 52, height: 52))
    imageView.image = icon
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.unregisterDraggedTypes()
    addSubview(imageView)

    let hint = NSTextField(labelWithString: "按住此图标，拖入系统设置列表")
    hint.alignment = .center
    hint.font = .systemFont(ofSize: 12, weight: .medium)
    hint.textColor = CaptureToolStyle.accent
    hint.frame = NSRect(x: 8, y: 18, width: frameRect.width - 16, height: 18)
    addSubview(hint)

    let name = NSTextField(labelWithString: appURL.lastPathComponent)
    name.alignment = .center
    name.font = .systemFont(ofSize: 10)
    name.textColor = CaptureToolStyle.secondary
    name.frame = NSRect(x: 8, y: 4, width: frameRect.width - 16, height: 14)
    addSubview(name)
  }

  required init?(coder: NSCoder) { nil }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    mouseDownEvent = event
  }

  override func mouseDragged(with event: NSEvent) {
    guard let down = mouseDownEvent else { return }
    let delta = hypot(event.locationInWindow.x - down.locationInWindow.x,
                      event.locationInWindow.y - down.locationInWindow.y)
    guard delta >= 3 else { return }
    mouseDownEvent = nil
    let item = NSDraggingItem(pasteboardWriter: appURL as NSURL)
    let icon = NSWorkspace.shared.icon(forFile: appURL.path)
    icon.size = NSSize(width: 56, height: 56)
    let local = convert(event.locationInWindow, from: nil)
    item.setDraggingFrame(NSRect(x: local.x - 28, y: local.y - 28, width: 56, height: 56), contents: icon)
    beginDraggingSession(with: [item], event: event, source: self)
  }

  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
    context == .outsideApplication ? [.copy, .link] : .copy
  }
}

extension NativeCaptureKitPlugin {
  func revealCurrentApp() throws {
    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
  }

  func showPermissionDragHelper(kind: String) throws {
    permissionPollTimer?.invalidate()
    permissionPollTimer = nil
    permissionHelperPanel?.close()
    permissionHelperPanel = nil

    let isAccessibility = kind == "accessibility"
    let settingsURL = URL(string: isAccessibility
      ? "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
      : "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
    NSWorkspace.shared.open(settingsURL)

    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
    let size = NSSize(width: 286, height: 256)
    let origin = NSPoint(
      x: screen.visibleFrame.maxX - size.width - 28,
      y: screen.visibleFrame.maxY - size.height - 64
    )
    let panel = NSPanel(
      contentRect: NSRect(origin: origin, size: size),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.isReleasedWhenClosed = false
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.isMovableByWindowBackground = true
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

    let root = NSView(frame: NSRect(origin: .zero, size: size))
    root.appearance = NSAppearance(named: .darkAqua)
    root.wantsLayer = true
    root.layer?.cornerRadius = CaptureToolStyle.radius
    root.layer?.backgroundColor = CaptureToolStyle.surface.cgColor
    root.layer?.borderWidth = 1
    root.layer?.borderColor = NSColor(srgbRed: 64/255, green: 80/255, blue: 71/255, alpha: 1).cgColor

    let title = NSTextField(labelWithString: isAccessibility ? "拖拽添加「辅助功能」权限" : "拖拽添加「录屏」权限")
    title.font = .systemFont(ofSize: 13, weight: .semibold)
    title.textColor = CaptureToolStyle.text
    title.frame = NSRect(x: 16, y: size.height - 32, width: size.width - 52, height: 20)
    root.addSubview(title)

    let closeBtn = NSButton(title: "✕", target: self, action: #selector(closePermissionDragHelper))
    closeBtn.isBordered = false
    closeBtn.font = .systemFont(ofSize: 13, weight: .medium)
    closeBtn.contentTintColor = CaptureToolStyle.secondary
    closeBtn.frame = NSRect(x: size.width - 34, y: size.height - 34, width: 24, height: 24)
    root.addSubview(closeBtn)

    let dragBox = DraggableAppIconView(frame: NSRect(x: 16, y: 102, width: size.width - 32, height: 112))
    root.addSubview(dragBox)

    let statusLabel = NSTextField(wrappingLabelWithString: isAccessibility
      ? "将上方 Kacha 图标拖入「辅助功能」列表并开启开关。"
      : "将上方 Kacha 图标拖入「录屏与系统录音」列表并开启开关。")
    statusLabel.font = .systemFont(ofSize: 11)
    statusLabel.textColor = CaptureToolStyle.secondary
    statusLabel.frame = NSRect(x: 16, y: 56, width: size.width - 32, height: 36)
    root.addSubview(statusLabel)

    let finderBtn = NSButton(title: "在 Finder 显示", target: self, action: #selector(revealCurrentAppAction))
    CaptureToolStyle.apply(to: finderBtn, primary: false)
    finderBtn.frame = NSRect(x: 16, y: 14, width: 120, height: 30)
    root.addSubview(finderBtn)

    let settingsBtn = NSButton(title: "打开系统设置", target: self, action: isAccessibility ? #selector(openAccessibilitySettingsAction) : #selector(openScreenSettingsAction))
    CaptureToolStyle.apply(to: settingsBtn, primary: true)
    settingsBtn.frame = NSRect(x: 146, y: 14, width: 124, height: 30)
    root.addSubview(settingsBtn)

    panel.contentView = root
    permissionHelperPanel = panel
    panel.orderFrontRegardless()

    permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self, weak statusLabel] _ in
      guard let self else { return }
      let granted = isAccessibility ? CGPreflightPostEventAccess() : CGPreflightScreenCaptureAccess()
      if granted {
        statusLabel?.stringValue = "✓ 已检测到权限生效"
        statusLabel?.textColor = CaptureToolStyle.accent
        self.permissionPollTimer?.invalidate()
        self.permissionPollTimer = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak self] in
          self?.closePermissionDragHelper()
        }
      }
    }
  }

  @objc func closePermissionDragHelper() {
    permissionPollTimer?.invalidate()
    permissionPollTimer = nil
    permissionHelperPanel?.close()
    permissionHelperPanel = nil
  }

  @objc private func revealCurrentAppAction() {
    try? revealCurrentApp()
  }

  @objc private func openScreenSettingsAction() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }

  @objc private func openAccessibilitySettingsAction() {
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
  }
}
