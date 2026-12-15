#!/bin/bash
# Verify a Developer ID release without modifying either bundle.
set -euo pipefail

usage() {
    echo "Usage: $0 APP [--previous APP] [--require-version-change]" >&2
    exit 2
}
fail() { echo "Upgrade verification failed: $*" >&2; exit 1; }
[[ $# -ge 1 ]] || usage
app=$1
shift
previous=""
require_change=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --previous)
            [[ $# -ge 2 && -n "$2" ]] || usage
            previous=$2
            shift 2
            ;;
        --require-version-change) require_change=1; shift ;;
        *) usage ;;
    esac
done

# These identify the published DrePilot Developer ID distribution.
bundle_id="local.hearth.dreo"
team_id="5Q3XW9T9W4"
developer_id="anchor apple generic and identifier \"$bundle_id\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$team_id\""

plist_value() {
    /usr/bin/plutil -extract "$2" raw -o - "$1/Contents/Info.plist"
}
verify_identity() {
    local bundle=$1 actual
    [[ -d "$bundle" ]] || fail "Missing bundle: $bundle"
    actual=$(plist_value "$bundle" CFBundleIdentifier) || fail "Missing bundle identifier: $bundle"
    [[ "$actual" == "$bundle_id" ]] || fail "Unexpected bundle identifier $actual: $bundle"
    /usr/bin/codesign --verify --deep --strict --all-architectures -R "=$developer_id" "$bundle" ||
        fail "Expected a valid DrePilot Developer ID signature from team $team_id: $bundle"
}
designated_requirement() {
    /usr/bin/codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'
}
bundle_version() {
    local short build
    short=$(plist_value "$1" CFBundleShortVersionString) || fail "Missing version: $1"
    build=$(plist_value "$1" CFBundleVersion) || fail "Missing build: $1"
    [[ -n "$short" && -n "$build" ]] || fail "Empty version or build: $1"
    echo "$short ($build)"
}
verify_previous() {
    local old=$1 old_req old_version new_version
    verify_identity "$old"
    old_req=$(designated_requirement "$old") || fail "Cannot read designated requirement: $old"
    [[ -n "$old_req" ]] || fail "No designated requirement: $old"
    # The existing Keychain authorization may retain the old requirement.
    /usr/bin/codesign --verify --strict --all-architectures -R "=$old_req" "$app" ||
        fail "Replacement does not satisfy the previous designated requirement: $old"
    old_version=$(bundle_version "$old") || exit 1
    new_version=$(bundle_version "$app") || exit 1
    if [[ "$require_change" == 1 ]]; then
        local old_build new_build
        old_build=$(plist_value "$old" CFBundleVersion)
        new_build=$(plist_value "$app" CFBundleVersion)
        [[ "$old_build" =~ ^[0-9]{1,9}$ && "$new_build" =~ ^[0-9]{1,9}$ ]] ||
            fail "Expected numeric DrePilot build numbers"
        ((10#$new_build > 10#$old_build)) || fail "Build must be newer than $old_version"
    fi
    echo "Verified continuity with $old: $old_version -> $new_version"
}

verify_identity "$app"
if [[ -n "$previous" ]]; then
    verify_previous "$previous"
else
    found=0
    for installed in "$HOME/Applications/DrePilot.app" /Applications/DrePilot.app; do
        if [[ -d "$installed" ]]; then
            verify_previous "$installed"
            found=1
        fi
    done
    if [[ "$found" == 0 ]]; then
        [[ "$require_change" == 0 ]] || fail "A previous bundle is required to check the version change"
        echo "Verified Developer ID identity; no installed bundle found for continuity comparison."
    fi
fi
