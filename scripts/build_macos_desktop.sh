#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
(cd apps/kacha && flutter build macos --release)
mkdir -p dist
# The direct-download build uses Accessibility for user-selected automatic
# scrolling. Keep the sandbox Release artifact intact for separate distribution.
/usr/bin/ditto apps/kacha/build/macos/Build/Products/Release/kacha.app dist/Kacha.app
/usr/libexec/PlistBuddy -c 'Set :KachaDistribution desktop' dist/Kacha.app/Contents/Info.plist 2>/dev/null || /usr/libexec/PlistBuddy -c 'Add :KachaDistribution string desktop' dist/Kacha.app/Contents/Info.plist
codesign --force --sign "${DEVELOPER_ID_APPLICATION:--}" --entitlements apps/kacha/macos/Runner/Desktop.entitlements dist/Kacha.app
codesign --verify --deep --strict dist/Kacha.app
KACHA_ENTITLEMENTS=apps/kacha/macos/Runner/Desktop.entitlements bash scripts/package_macos.sh dist/Kacha.app
