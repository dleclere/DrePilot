#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v uvx >/dev/null || { echo "Install uv to run dmgbuild." >&2; exit 1; }
Scripts/build.sh
swift Scripts/InstallerArtwork.swift .build
version=$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)
name="DrePilot-$version.dmg"
stage=$(mktemp -d "$PWD/.build/installer.XXXXXX")
mount="$stage/mount"
cleanup() {
    if [[ -e "$mount/DrePilot.app" ]]; then hdiutil detach "$mount" || return; fi
    rm -rf "$stage"
}
trap cleanup EXIT
image="$stage/$name"
uvx --python 3.12 --from 'dmgbuild==1.6.7' dmgbuild -s Scripts/dmg-settings.py DrePilot "$image"
if [[ -n "${SIGNING_IDENTITY:-}" && "$SIGNING_IDENTITY" != "-" ]]; then
    codesign --sign "$SIGNING_IDENTITY" --timestamp "$image"
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then
        xcrun notarytool submit "$image" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$image"
        xcrun stapler validate "$image"
    fi
fi
hdiutil verify "$image"
hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$mount" "$image"
[[ "$(readlink "$mount/Applications")" == "/Applications" ]]
[[ -s "$mount/.DS_Store" && -s "$mount/.background.tiff" ]]
ditto "$mount/DrePilot.app" "$stage/DrePilot.app"
codesign --verify --strict --deep --all-architectures --verbose=2 "$stage/DrePilot.app"
cmp "$stage/DrePilot.app/Contents/MacOS/DrePilot" dist/DrePilot.app/Contents/MacOS/DrePilot
hdiutil detach "$mount"
mv "$image" dist/
cd dist
shasum -a 256 "$name" > "$name.sha256"
shasum -a 256 -c "$name.sha256"
