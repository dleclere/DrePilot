# Mac App Store build

The Mac App Store app uses the same Swift sources and bundle identifier as
the direct download. Both the app and its embedded DrePilotWidgets extension
run in App Sandbox. Only the main app requests outbound network access and
read-only access to files selected in the thermometer picker.
Generated files and distribution packages stay out of Git.

## Archive

Use Xcode with a signed-in Apple Developer account, Python 3 and XcodeGen
(tested with 2.49.1). Set `XCODEGEN` to the executable path if it isn't on
your PATH. For each new upload, increment `CURRENT_PROJECT_VERSION` in
[`project.yml`](project.yml) and check `MARKETING_VERSION` against the
macOS version in App Store Connect. Keep the app and widget versions and build
numbers in sync.

The app and widget use the same Apple Developer team. Their shared macOS
application group is the team ID followed by `.local.hearth.dreo.widgets`.
The archive command supplies the team to both targets. See Apple’s guidance
on [macOS app groups](https://developer.apple.com/documentation/xcode/accessing-app-group-containers).

Use this command to generate the Xcode project, icons and plists without signing or archiving.

```sh
Scripts/archive-store.sh --generate-only
```

The script also looks for XcodeGen under `.build/store-tools/xcodegen/`.

Run these commands from the repository root with your team ID.

```sh
export DEVELOPMENT_TEAM=YOUR_TEAM_ID
swift test
Scripts/archive-store.sh
```

The script checks the signatures, both app CPU architectures, the privacy
manifest, the sandbox entitlement and the shared group on both bundles. It
leaves the direct download in `dist/` untouched.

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
