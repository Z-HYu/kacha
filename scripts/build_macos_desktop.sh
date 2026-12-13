#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
(cd apps/kacha && flutter build macos --release)
mkdir -p dist
# The direct-download build uses Accessibility for user-selected automatic
# scrolling. Keep the sandbox Release artifact intact for separate distribution.
/usr/bin/ditto apps/kacha/build/macos/Build/Products/Release/kacha.app dist/Kacha.app
/usr/libexec/PlistBuddy -c 'Set :KachaDistribution desktop' dist/Kacha.app/Contents/Info.plist 2>/dev/null || /usr/libexec/PlistBuddy -c 'Add :KachaDistribution string desktop' dist/Kacha.app/Contents/Info.plist
sign_identity="${DEVELOPER_ID_APPLICATION:-}"
if [[ -z "$sign_identity" ]]; then
  if security find-identity -p codesigning 2>/dev/null | grep -q '"Kacha Dev"'; then
    sign_identity="Kacha Dev"
    echo '检测到本地代码签名证书 "Kacha Dev"：将用于稳定签名以保留 macOS 权限。'
  else
    sign_identity="-"
  fi
fi
codesign --force --sign "$sign_identity" --entitlements apps/kacha/macos/Runner/Desktop.entitlements dist/Kacha.app
codesign --verify --deep --strict dist/Kacha.app
KACHA_ENTITLEMENTS=apps/kacha/macos/Runner/Desktop.entitlements bash scripts/package_macos.sh dist/Kacha.app
