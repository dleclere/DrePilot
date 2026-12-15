#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${DEVELOPMENT_TEAM:?Set DEVELOPMENT_TEAM to the Apple Developer team ID}"
gen="${XCODEGEN:-xcodegen}"
out="$PWD/Store/Generated"
mkdir -p "$out/Assets.xcassets/AppIcon.appiconset" dist/AppStore
cp LICENSE "$out/DrePilot-LICENSE.txt"
swift Scripts/Icon.swift "$out/Assets.xcassets/AppIcon.appiconset"
python3 - <<'PY'
from pathlib import Path
import json, plistlib
out = Path('Store/Generated')
info = plistlib.loads(Path('Resources/Info.plist').read_bytes())
info.pop('CFBundleIconFile', None)
info.update(CFBundleIdentifier='$(PRODUCT_BUNDLE_IDENTIFIER)', CFBundleVersion='$(CURRENT_PROJECT_VERSION)',
            CFBundleShortVersionString='$(MARKETING_VERSION)', CFBundleExecutable='$(EXECUTABLE_NAME)',
            CFBundleDevelopmentRegion='en', NSLocalNetworkUsageDescription='DrePilot can read a thermometer or Home Assistant server you choose on your local network.')
(out/'Info.plist').write_bytes(plistlib.dumps(info))
assets = out/'Assets.xcassets'
catalog = {'info': {'author':'xcode', 'version':1}}
(assets/'Contents.json').write_text(json.dumps(catalog))
images = []
for size in (16, 32, 128, 256, 512):
    for scale in (1, 2):
        dims = f'{size}x{size}'
        filename = 'icon_' + dims + ('@2x' if scale == 2 else '') + '.png'
        images.append(dict(size=dims, scale=f'{scale}x', idiom='mac', filename=filename))
(assets/'AppIcon.appiconset'/'Contents.json').write_text(json.dumps(dict(catalog, images=images)))
PY
plutil -lint "$out/Info.plist" Store/DrePilot.entitlements Store/PrivacyInfo.xcprivacy
"$gen" generate --spec Store/project.yml
xcodebuild archive -project Store/DrePilot.xcodeproj -scheme DrePilot -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$PWD/.build/StoreDerivedData" \
    -archivePath "$PWD/dist/AppStore/DrePilot.xcarchive" -allowProvisioningUpdates \
    DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" ARCHS="arm64 x86_64"
app="$PWD/dist/AppStore/DrePilot.xcarchive/Products/Applications/DrePilot.app"
codesign --verify --strict --deep --all-architectures "$app"
xcrun lipo "$app/Contents/MacOS/DrePilot" -verify_arch arm64 x86_64
test -f "$app/Contents/Resources/PrivacyInfo.xcprivacy"
codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -extract 'com\.apple\.security\.app-sandbox' raw -o - - | grep -qx true
