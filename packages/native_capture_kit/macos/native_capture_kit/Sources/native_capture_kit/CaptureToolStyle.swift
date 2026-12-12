import Cocoa

/// Matches the capture toolbar; never changes the dashboard appearance.
enum CaptureToolStyle {
  static let surface = NSColor(srgbRed: 32/255, green: 41/255, blue: 35/255, alpha: 1)
  static let accent = NSColor(srgbRed: 138/255, green: 225/255, blue: 183/255, alpha: 1)
  static let primary = NSColor(srgbRed: 39/255, green: 123/255, blue: 98/255, alpha: 1)
  static let text = NSColor.white
  static let secondary = NSColor(srgbRed: 179/255, green: 194/255, blue: 184/255, alpha: 1)
  static let radius: CGFloat = 13

  static func apply(to panel: NSPanel) {
    panel.appearance = NSAppearance(named: .darkAqua)
    panel.backgroundColor = surface
    panel.titlebarAppearsTransparent = true
  }

  static func apply(to button: NSButton, primary: Bool = false) {
    button.bezelStyle = .rounded
    button.bezelColor = primary ? self.primary : surface
    button.contentTintColor = text
    button.font = .systemFont(ofSize: 13, weight: .medium)
    button.attributedTitle = NSAttributedString(string: button.title, attributes: [
      .foregroundColor: text,
      .font: NSFont.systemFont(ofSize: 13, weight: .medium)
    ])
  }
}
