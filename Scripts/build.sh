#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
stage=$(mktemp -d "$PWD/.build/bundle.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/DrePilot.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
widget="$app/Contents/PlugIns/DrePilotWidgets.appex"
mkdir -p "$widget/Contents/MacOS"
slices=()
widget_slices=()
for arch in arm64 x86_64; do
    flags=(-c release --arch "$arch" -Xswiftc -gnone)
    swift build "${flags[@]}" --product DrePilot
    bin=$(swift build "${flags[@]}" --show-bin-path)
    slices+=("$bin/DrePilot")
    xcrun swiftc -O -parse-as-library -application-extension -target "$arch-apple-macosx14.0" \
        -module-name DrePilotWidgets -Xlinker -e -Xlinker _NSExtensionMain \
        Widgets/*.swift Sources/DrePilot/WidgetShared/*.swift -o "$stage/widgets-$arch"
    widget_slices+=("$stage/widgets-$arch")
done
widget_exe="$widget/Contents/MacOS/DrePilotWidgets"
xcrun lipo -create "${widget_slices[@]}" -output "$widget_exe"
xcrun lipo "$widget_exe" -verify_arch arm64 x86_64
xcrun strip -S -x "$widget_exe"
exe="$app/Contents/MacOS/DrePilot"
xcrun lipo -create "${slices[@]}" -output "$exe"
xcrun lipo "$exe" -verify_arch arm64 x86_64
xcrun strip -S -x "$exe"
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/DrePilot-LICENSE.txt"
cp Resources/*LICENSE.txt "$app/Contents/Resources/"
swift Scripts/Icon.swift "$stage/DrePilot.iconset"
iconutil -c icns "$stage/DrePilot.iconset" -o "$app/Contents/Resources/DrePilot.icns"
plutil -lint "$app/Contents/Info.plist"
identity="${SIGNING_IDENTITY:--}"
timestamp="--timestamp=none"
team=""
if [[ "$identity" != "-" ]]; then
    timestamp="--timestamp"
    # Determine the team before signing either bundle, using a staged slice.
    codesign --force --sign "$identity" --timestamp=none "$stage/widgets-arm64"
    team=$(codesign -dv --verbose=4 "$stage/widgets-arm64" 2>&1 | sed -n 's/^TeamIdentifier=//p')
    [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || { echo "No signing team found" >&2; exit 1; }
fi
python3 - "$stage" "$team" <<'PY'
import plistlib, sys
from pathlib import Path
stage, team = Path(sys.argv[1]), sys.argv[2]
app = stage / "DrePilot.app/Contents"
info = plistlib.loads((app / "Info.plist").read_bytes())
widget = plistlib.loads(Path("Widgets/Info.plist").read_bytes())
widget.update(CFBundleName="DrePilotWidgets", CFBundleExecutable="DrePilotWidgets",
              CFBundleIdentifier=info["CFBundleIdentifier"] + ".widgets",
              CFBundleShortVersionString=info["CFBundleShortVersionString"],
              CFBundleVersion=info["CFBundleVersion"], CFBundleSupportedPlatforms=["MacOSX"])
entitlements = plistlib.loads(Path("Widgets/Widget.entitlements").read_bytes())
groups = "com.apple.security.application-groups"
if team:
    group = info["DrePilotWidgetGroup"].replace("$(DEVELOPMENT_TEAM)", team)
    info["DrePilotWidgetGroup"] = widget["DrePilotWidgetGroup"] = group
    entitlements[groups] = [group]
    (stage / "host.entitlements").write_bytes(plistlib.dumps({groups: [group]}))
else:
    # Ad-hoc signatures have no team and cannot share an app group.
    del info["DrePilotWidgetGroup"], widget["DrePilotWidgetGroup"], entitlements[groups]
(app / "Info.plist").write_bytes(plistlib.dumps(info))
(app / "PlugIns/DrePilotWidgets.appex/Contents/Info.plist").write_bytes(plistlib.dumps(widget))
(stage / "widget.entitlements").write_bytes(plistlib.dumps(entitlements))
PY
codesign --force --sign "$identity" --options runtime "$timestamp" --entitlements "$stage/widget.entitlements" "$widget"
if [[ -n "$team" ]]; then
    codesign --force --sign "$identity" --options runtime "$timestamp" --entitlements "$stage/host.entitlements" "$app"
else
    codesign --force --sign "$identity" --options runtime "$timestamp" "$app"
fi
codesign --verify --deep --strict --all-architectures --verbose=2 "$app"
if [[ -e dist/DrePilot.app ]]; then mv dist/DrePilot.app "$stage/old.app"; fi
mv "$app" dist/
echo "Ready at $PWD/dist/DrePilot.app"
