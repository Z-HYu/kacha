import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  override func awakeFromNib() {
    // macOS permission restarts may reopen every registered copy of this bundle.
    // Only the first process may install plugins and own the capture shortcut.
    let current = NSRunningApplication.current
    if let bundleID = Bundle.main.bundleIdentifier,
       let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
         .filter({ !$0.isTerminated && $0.processIdentifier != current.processIdentifier })
         .filter({ ($0.launchDate ?? .distantPast) < (current.launchDate ?? .distantFuture) ||
           ($0.launchDate == current.launchDate && $0.processIdentifier < current.processIdentifier) })
         .first {
      orderOut(nil)
      DispatchQueue.main.async {
        existing.activate(options: [])
        NSApp.terminate(nil)
      }
      super.awakeFromNib()
      return
    }
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(NSRect(x: windowFrame.minX, y: windowFrame.minY, width: 1080, height: 740), display: true)
    self.minSize = NSSize(width: 800, height: 600)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
