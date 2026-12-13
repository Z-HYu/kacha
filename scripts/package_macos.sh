#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app_path=${1:-apps/kacha/build/macos/Build/Products/Release/kacha.app}
output_path=${2:-dist}
[[ -d "$app_path" ]] || { echo '请先运行 flutter build macos --release' >&2; exit 1; }
mkdir -p "$output_path"
output_path=$(cd "$output_path" && pwd)

staging=$(mktemp -d /tmp/kacha-dmg.XXXXXX)
rw_dmg=$(mktemp -u /tmp/kacha-rw.XXXXXX).dmg
mount_point=""

cleanup() {
  if [[ -n "$mount_point" && -d "$mount_point" ]]; then
    hdiutil detach "$mount_point" -force >/dev/null 2>&1 || true
  fi
  rm -rf "$staging" "$rw_dmg"
}
trap cleanup EXIT

/usr/bin/ditto "$app_path" "$staging/Kacha.app"
ln -s /Applications "$staging/Applications"

if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  while IFS= read -r -d '' framework; do
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$framework"
  done < <(find "$staging/Kacha.app/Contents/Frameworks" -depth -name '*.framework' -print0)
  codesign --force --options runtime --timestamp --entitlements "${KACHA_ENTITLEMENTS:-apps/kacha/macos/Runner/Release.entitlements}" \
    --sign "$DEVELOPER_ID_APPLICATION" "$staging/Kacha.app"
  codesign --verify --deep --strict "$staging/Kacha.app"
  image_name=Kacha.dmg
else
  image_name=Kacha-dev.dmg
  echo '未提供 Developer ID：生成本地测试用 DMG，未签名公证。'
fi

# Generate a clean 2x Retina drag-to-Applications installer background using native AppKit/CoreGraphics.
mkdir -p "$staging/.background"
bg_file="$staging/.background/bg.png"
swift - "$bg_file" <<'SWIFT'
import AppKit
import CoreGraphics

let outPath = CommandLine.arguments[1]
let width = 1280, height = 800
guard let rep = NSBitmapImageRep(
  bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { exit(1) }
rep.size = NSSize(width: 640, height: 400)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Soft Kacha light sage background gradient.
let colors = [
  NSColor(srgbRed: 0.969, green: 0.973, blue: 0.961, alpha: 1).cgColor,
  NSColor(srgbRed: 0.914, green: 0.941, blue: 0.894, alpha: 1).cgColor,
] as CFArray
if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
  ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 400), end: CGPoint(x: 640, y: 0), options: [])
}

let accent = NSColor(srgbRed: 0.153, green: 0.482, blue: 0.384, alpha: 1)
let subtle = NSColor(srgbRed: 0.471, green: 0.506, blue: 0.459, alpha: 1)

// Dashed drop-zone cards aligned behind Kacha.app (175, 205) and Applications (465, 205).
for cx in [175.0, 465.0] {
  let card = NSRect(x: cx - 76, y: 400 - 205 - 82, width: 152, height: 164)
  let path = NSBezierPath(roundedRect: card, xRadius: 18, yRadius: 18)
  NSColor.white.withAlphaComponent(0.68).setFill()
  path.fill()
  accent.withAlphaComponent(0.28).setStroke()
  path.lineWidth = 1.5
  let dashes: [CGFloat] = [5, 4]
  path.setLineDash(dashes, count: 2, phase: 0)
  path.stroke()
}

// Center drag arrow from Kacha.app to Applications.
let arrowY: CGFloat = 400 - 205
let shaft = NSBezierPath()
shaft.move(to: NSPoint(x: 274, y: arrowY))
shaft.line(to: NSPoint(x: 358, y: arrowY))
accent.setStroke()
shaft.lineWidth = 3.2
shaft.lineCapStyle = .round
shaft.stroke()

let head = NSBezierPath()
head.move(to: NSPoint(x: 344, y: arrowY + 11))
head.line(to: NSPoint(x: 361, y: arrowY))
head.line(to: NSPoint(x: 344, y: arrowY - 11))
head.lineWidth = 3.2
head.lineCapStyle = .round
head.lineJoinStyle = .round
head.stroke()

let para = NSMutableParagraphStyle()
para.alignment = .center

let title = NSAttributedString(
  string: "拖动 Kacha 到「应用程序」完成安装",
  attributes: [
    .font: NSFont.systemFont(ofSize: 18, weight: .semibold),
    .foregroundColor: NSColor(srgbRed: 0.125, green: 0.153, blue: 0.149, alpha: 1),
    .paragraphStyle: para,
  ]
)
title.draw(in: NSRect(x: 40, y: 336, width: 560, height: 30))

let footer = NSAttributedString(
  string: "Kacha · 咔嚓  |  轻巧、离线优先的桌面截图与标注工具",
  attributes: [
    .font: NSFont.systemFont(ofSize: 11.5, weight: .regular),
    .foregroundColor: subtle,
    .paragraphStyle: para,
  ]
)
footer.draw(in: NSRect(x: 40, y: 30, width: 560, height: 22))

NSGraphicsContext.restoreGraphicsState()
guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: outPath))
SWIFT
chflags hidden "$staging/.background"

# Build a temporary read-write DMG so Finder can lay out the drag-and-drop window.
vol_name="Kacha"
hdiutil create -volname "$vol_name" -srcfolder "$staging" -ov -format UDRW -fs HFS+ "$rw_dmg" >/dev/null

# Apply visual Finder layout when a GUI session is available (gracefully skipped on headless CI).
if [[ -z "${CI:-}" ]]; then
  attach_output=$(hdiutil attach -readwrite -noverify -noautoopen "$rw_dmg")
  mount_point=$(printf '%s\n' "$attach_output" | awk '/\/Volumes\// { idx = index($0, "/Volumes/"); print substr($0, idx); exit }')
  if [[ -n "$mount_point" && -d "$mount_point" ]]; then
    vol_disk=$(basename "$mount_point")
    osascript <<APPLESCRIPT || true
tell application "Finder"
  tell disk "$vol_disk"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {240, 180, 880, 580}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 104
    set text size of opts to 13
    set background picture of opts to file ".background:bg.png"
    set position of item "Kacha.app" of container window to {175, 205}
    set position of item "Applications" of container window to {465, 205}
    close
    open
    update without registering applications
    delay 1
  end tell
end tell
APPLESCRIPT
    sync
    hdiutil detach "$mount_point" >/dev/null 2>&1 || hdiutil detach "$mount_point" -force >/dev/null 2>&1 || true
    mount_point=""
  fi
fi

rm -f "$output_path/$image_name"
hdiutil convert "$rw_dmg" -format UDZO -imagekey zlib-level=9 -o "$output_path/$image_name" >/dev/null

if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  codesign --timestamp --sign "$DEVELOPER_ID_APPLICATION" "$output_path/$image_name"
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]] || { echo '公证前必须配置 Developer ID。' >&2; exit 1; }
  xcrun notarytool submit "$output_path/$image_name" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$output_path/$image_name"
  xcrun stapler validate "$output_path/$image_name"
fi
hdiutil verify "$output_path/$image_name"
echo "$output_path/$image_name"
