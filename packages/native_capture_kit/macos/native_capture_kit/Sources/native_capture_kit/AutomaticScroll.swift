import Cocoa
import ApplicationServices

/// Waits for each scroll's captured pixels before sending another wheel event.
/// The bounded step retains ample overlap, including on small selections.
final class AutomaticScroll {
  let point: CGPoint
  let pid: pid_t
  let windowID: CGWindowID
  let windowBounds: CGRect
  let step: Int32
  var timer: Timer?
  let pacer = AutomaticScrollPacer()
  var stopped = false
  private(set) var completionReason: String?
  var finished: ((String) -> Void)?
  var targetIsFrontmost: () -> Bool
  init(point: CGPoint, pid: pid_t, windowID: CGWindowID, windowBounds: CGRect, viewportHeight: CGFloat) {
    self.point = point; self.pid = pid; self.windowID = windowID; self.windowBounds = windowBounds
    step = Int32(max(12, min(160, viewportHeight / 4)))
    targetIsFrontmost = {
      let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
      return front == pid || front == ProcessInfo.processInfo.processIdentifier
    }
  }
  func observe(height: Int, mismatch: Bool) {
    pacer.observe(height: height, mismatch: mismatch, now: ProcessInfo.processInfo.systemUptime)
  }

  func start() {
    NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    pacer.begin(now: ProcessInfo.processInfo.systemUptime)
    timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in self?.tick() }
  }
  func stop() { stopped = true; timer?.invalidate(); timer = nil }
  func complete(_ reason: String) {
    completionReason = reason
    NSLog("Kacha automatic scroll stopped: %@", reason)
    stop(); finished?(reason)
  }
  func tick() {
    guard !stopped else { return }
    let now = ProcessInfo.processInfo.systemUptime
    guard targetIsFrontmost(), CGPreflightPostEventAccess() else {
      complete("已停止自动滚动：目标窗口失去焦点或权限已变更。"); return
    }
    // Revalidate the actual window under the selected point. Never scroll a
    // different window merely because it belongs to the same application.
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    let target = windows.first { item in
      guard item[kCGWindowLayer as String] as? Int == 0,
        item[kCGWindowOwnerPID as String] as? Int != Int(ProcessInfo.processInfo.processIdentifier),
        let bounds = item[kCGWindowBounds as String] as? [String: Any],
        let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return false }
      return rect.contains(point)
    }
    guard target?[kCGWindowNumber as String] as? UInt32 == windowID,
      let bounds = target?[kCGWindowBounds as String] as? [String: Any],
      CGRect(dictionaryRepresentation: bounds as CFDictionary) == windowBounds else {
      complete("已停止自动滚动：选中的窗口已移动或被遮挡。"); return
    }
    switch pacer.next(now: now) {
    case .wait: return
    case .stop(let reason): complete(reason); return
    case .step: break
    }
    guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
      wheel1: -step, wheel2: 0, wheel3: 0) else { complete("无法发送滚动事件。"); return }
    event.location = point
    event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(windowID))
    event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(windowID))
    event.flags = []
    // Let WindowServer route the wheel event by its screen location. Direct
    // PID delivery bypasses this routing and Chromium ignores those events.
    event.post(tap: .cgSessionEventTap)
  }
  deinit { timer?.invalidate() }
}

/// Pure pacing logic, also exercised without screen or Accessibility access.
final class AutomaticScrollPacer {
  enum Action: Equatable { case wait, step, stop(String) }
  private var height = 0, before = 0, unchanged = 0
  private var lastChange = 0.0, began = 0.0
  private var sentAt: Double?
  private var mismatch = false, advanced = false
  func begin(now: Double) { began = now; lastChange = now }
  func observe(height: Int, mismatch: Bool, now: Double) {
    if height != self.height { lastChange = now }
    self.height = height; self.mismatch = mismatch
  }
  func next(now: Double) -> Action {
    if now - began > 180 { return .stop("已达自动滚动时间上限，保留已截取内容。") }
    if height == 0 { return now - began > 4 ? .stop("未收到画面，已停止自动滚动。") : .wait }
    if let sentAt {
      if height > before {
        if now - lastChange < 0.3 { return .wait }
        unchanged = 0; advanced = true
      } else {
        if now - sentAt <= 1.3 { return .wait }
        if mismatch { return .stop("拼接未匹配，已停止并保留已截取内容。") }
        unchanged += 1
        if unchanged >= 3 {
          return .stop(advanced ? "已到页面底部，自动滚动完成。" : "选区内容未滚动。请确认选择了可滚动内容；已保留当前画面。")
        }
      }
    }
    before = height; sentAt = now
    return .step
  }
}
