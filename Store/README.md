# Mac App Store build

The Mac App Store target uses the same Swift sources and bundle identifier as
the direct download. It enables App Sandbox and requests outbound network
access and read-only access to files selected in the thermometer picker.
Generated files and distribution packages stay out of Git.

## Archive

Use Xcode with a signed-in Apple Developer account, Python 3 and XcodeGen
(tested with 2.49.1). Set `XCODEGEN` to the executable path if it isn't on
your PATH. For each new upload, increment `CURRENT_PROJECT_VERSION` in
[`project.yml`](project.yml) and check `MARKETING_VERSION` against the
macOS version in App Store Connect.

Run these commands from the repository root with your team ID.

```sh
export DEVELOPMENT_TEAM=YOUR_TEAM_ID
swift test
Scripts/archive-store.sh
```

The script checks the signature, both CPU architectures, the privacy manifest
and the sandbox entitlement. It leaves the direct download in `dist/` untouched.

## Upload

The following command sends the archive to App Store Connect using automatic
distribution signing. It preserves the version and build number in the archive.

```sh
xcodebuild -exportArchive \
    -archivePath "$PWD/dist/AppStore/DrePilot.xcarchive" \
    -exportOptionsPlist Store/ExportOptions.plist \
    -exportPath "$PWD/dist/AppStore/Upload" \
    -allowProvisioningUpdates
```

Check the macOS build under TestFlight in App Store Connect after processing.
App Review and public release are separate steps.
