import Cocoa
import ApplicationServices

extension NativeCaptureKitPlugin {
  func requestAutoScrollAccess() throws -> Bool {
    if CGPreflightPostEventAccess() { return true }
    if !requestedAutoScrollPermission {
      requestedAutoScrollPermission = true
      _ = CGRequestPostEventAccess()
    }
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    return CGPreflightPostEventAccess()
  }
}
