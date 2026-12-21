# Building DrePilot

To install the app, download the ZIP from the [latest release](https://github.com/dleclere/DrePilot/releases/latest) and follow the [setup guide](Guide.md#get-started).

## Build from source

Use Xcode 26 or later with the macOS 26 SDK. DrePilot runs on macOS 14 and later and has no third-party runtime dependencies.

```sh
git clone https://github.com/dleclere/DrePilot.git
cd DrePilot
swift test
Scripts/build.sh
open dist/DrePilot.app
```

The [SwiftUI app](../Sources/DrePilot) uses [ThermalCore](../Sources/ThermalCore) for Dreo requests, device state and history. The [website](../docs) is static and needs no build step.

The build script creates a universal app for Apple silicon and Intel. It uses ad hoc signing by default. To share readings with the [WidgetKit extension](../Widgets), set `SIGNING_IDENTITY` to your Developer ID Application identity when running `Scripts/build.sh`. The script uses the same macOS app group for both bundles. The extension receives no account tokens and has no network entitlement.

## Verify a download

To check the ZIP, save the [SHA-256 checksum file](https://github.com/dleclere/DrePilot/releases/download/v1.10.0/DrePilot-1.10.0.zip.sha256) alongside the original ZIP in Downloads. Then run this in Terminal.

```sh
cd ~/Downloads
shasum -a 256 -c DrePilot-1.10.0.zip.sha256
```

The expected result is `DrePilot-1.10.0.zip: OK`.

To check the installed app with Gatekeeper, run this command.

```sh
spctl --assess --type execute --verbose=2 /Applications/DrePilot.app
```

If you installed DrePilot in your personal Applications folder, use `~/Applications/DrePilot.app` instead. Gatekeeper should report `accepted` and `source=Notarized Developer ID`. The app includes Apple’s notarization ticket.

## Packaging for maintainers

For a ZIP release, export the notarized Developer ID app from Xcode. Place the app with its stapled ticket at `dist/DrePilot.app` and run `Scripts/package-zip.sh`. The script extracts the ZIP and checks the app version, both architectures, signing identity, notarization ticket and Gatekeeper assessment. It also creates a SHA-256 checksum.

The script checks the published bundle identifier and Developer ID team, then tests the extracted app against the installed app’s code signing requirement. To check an upgrade from a specific version, point it to the previous app.

```sh
UPGRADE_PREVIOUS_APP="$HOME/Applications/DrePilot.app" REQUIRE_UPGRADE_VERSION_CHANGE=1 Scripts/package-zip.sh
```

For a DMG, `Scripts/package.sh` builds both architectures and verifies an extracted copy. It uses [uv](https://docs.astral.sh/uv/) to run a pinned version of dmgbuild. To sign and notarize the DMG, set `SIGNING_IDENTITY` to a Developer ID Application identity and `NOTARY_PROFILE` to an existing notarytool Keychain profile before packaging.

## Integration credits

DrePilot uses work from [pydreo-cloud](https://pypi.org/project/pydreo-cloud/1.0.0/), [hass-dreoverse](https://github.com/dreo-team/hass-dreoverse) and [pydreo-community](https://pypi.org/project/pydreo-community/1.14.0/). Their [MIT notices](../Resources) ship in every app bundle. The fan controls follow [Dreo’s Home Assistant integration](https://github.com/dreo-team/hass-dreoverse/blob/86327d5547b7dd759db51df842acb14d1b154717/custom_components/dreo/fan.py).
