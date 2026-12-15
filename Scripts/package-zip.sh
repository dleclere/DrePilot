#!/bin/bash
# Package the exact stapled app exported by Xcode. Re-signing would invalidate its ticket.
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/DrePilot.app"
version=$(plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)
name="DrePilot-$version.zip"
for key in CFBundleIdentifier CFBundleShortVersionString CFBundleVersion; do
    expected=$(plutil -extract "$key" raw -o - Resources/Info.plist)
    if [[ "$(plutil -extract "$key" raw -o - "$app/Contents/Info.plist")" != "$expected" ]]; then
        echo "The exported app has an unexpected $key." >&2
        exit 1
    fi
done
stage=$(mktemp -d "$PWD/dist/.distribution.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/$name"
ditto -x -k "$stage/$name" "$stage/check"
copy="$stage/check/DrePilot.app"
diff -qr "$app" "$copy"
xcrun lipo "$copy/Contents/MacOS/DrePilot" -verify_arch arm64 x86_64
codesign --verify --deep --strict --all-architectures --verbose=2 "$copy"
xcrun stapler validate "$copy"
spctl --assess --type execute --verbose=4 "$copy"
syspolicy_check distribution "$copy"
(
    cd "$stage"
    shasum -a 256 "$name" > "$name.sha256"
    shasum -a 256 -c "$name.sha256"
)
mv "$stage/$name" "$stage/$name.sha256" dist/
