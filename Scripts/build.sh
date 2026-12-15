#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build dist
stage=$(mktemp -d "$PWD/.build/bundle.XXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/DrePilot.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
slices=()
for arch in arm64 x86_64; do
    flags=(-c release --arch "$arch" -Xswiftc -gnone)
    swift build "${flags[@]}" --product DrePilot
    bin=$(swift build "${flags[@]}" --show-bin-path)
    slices+=("$bin/DrePilot")
done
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
if [[ "$identity" != "-" ]]; then timestamp="--timestamp"; fi
codesign --force --sign "$identity" --options runtime "$timestamp" "$app"
codesign --verify --deep --strict --all-architectures --verbose=2 "$app"
if [[ -e dist/DrePilot.app ]]; then mv dist/DrePilot.app "$stage/old.app"; fi
mv "$app" dist/
echo "Ready at $PWD/dist/DrePilot.app"
