import Cocoa
import ServiceManagement
import Security

struct KachaPreferences {
  static let defaults = UserDefaults.standard
  static func json(shortcut: String?) throws -> String {
    let values: [String: Any] = [
      "autoSavePath": defaults.string(forKey: "autoSavePath") ?? "",
      "autoSave": defaults.bool(forKey: "autoSave"),
      "launchAtLogin": SMAppService.mainApp.status == .enabled,
      "loginApprovalRequired": SMAppService.mainApp.status == .requiresApproval,
      "shortcut": defaults.string(forKey: "captureShortcut") ?? "cmdShiftA",
      "actualShortcut": shortcut ?? "",
      "aiEndpoint": defaults.string(forKey: "aiEndpoint") ?? "https://api.openai.com/v1/chat/completions",
      "aiModel": defaults.string(forKey: "aiModel") ?? "",
      "aiKeyConfigured": !(try key()).isEmpty,
      "language": defaults.string(forKey: "language") ?? "system"]
    return String(data: try JSONSerialization.data(withJSONObject: values), encoding: .utf8)!
  }
  static func key() throws -> String {
    var query = keyQuery(); query[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return "" }
    guard status == errSecSuccess, let data = result as? Data else {
      throw ScrollStitcher.StitchError.message("无法读取钥匙串中的 API Key。")
    }
    return String(data: data, encoding: .utf8) ?? ""
  }
  static func keyQuery() -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.kacha.ai", kSecAttrAccount as String: "api-key"]
  }
  static func setKey(_ value: String) throws {
    let query = keyQuery()
    if value.isEmpty { let s = SecItemDelete(query as CFDictionary); guard s == errSecSuccess || s == errSecItemNotFound else { throw ScrollStitcher.StitchError.message("无法删除 API Key。") }; return }
    let update = [kSecValueData as String: Data(value.utf8)]
    var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
    if status == errSecItemNotFound { status = SecItemAdd(query.merging(update) { _, new in new } as CFDictionary, nil) }
    guard status == errSecSuccess else { throw ScrollStitcher.StitchError.message("API Key 保存到钥匙串失败。") }
  }
  static func autoSave(_ data: Data, extension ext: String) throws -> URL? {
    guard defaults.bool(forKey: "autoSave") else { return nil }
    guard let bookmark = defaults.data(forKey: "autoSaveBookmark") else { throw ScrollStitcher.StitchError.message("请重新选择自动保存文件夹。") }
    var stale = false
    let folder = try URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale)
    guard folder.startAccessingSecurityScopedResource() else { throw ScrollStitcher.StitchError.message("自动保存目录权限已失效，请重新选择目录。") }
    defer { folder.stopAccessingSecurityScopedResource() }
    if stale { defaults.set(try folder.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil), forKey: "autoSaveBookmark") }
    let url = folder.appendingPathComponent("Kacha-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).\(ext)")
    try data.write(to: url, options: .atomic); return url
  }
}
