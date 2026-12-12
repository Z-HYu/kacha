#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app_path=${1:-apps/kacha/build/macos/Build/Products/Release/kacha.app}
output_path=${2:-dist}
[[ -d "$app_path" ]] || { echo '请先运行 flutter build macos --release' >&2; exit 1; }
mkdir -p "$output_path"
output_path=$(cd "$output_path" && pwd)
staging=$(mktemp -d /tmp/kacha-dmg.XXXXXX)
trap 'rm -rf "$staging"' EXIT
/usr/bin/ditto "$app_path" "$staging/Kacha.app"
ln -s /Applications "$staging/Applications"
if [[ -n "${DEVELOPER_ID_APPLICATION:-}" ]]; then
  # Sign nested frameworks first; preserve the app sandbox entitlements.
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
hdiutil create -volname Kacha -srcfolder "$staging" -ov -format UDZO "$output_path/$image_name"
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
