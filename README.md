<p align="center">
  <a href="https://dleclere.github.io/DrePilot/"><img src="docs/assets/icon.png" width="108" height="108" alt="DrePilot app icon"></a>
</p>

<h1 align="center">DrePilot</h1>

<p align="center"><strong>Your Dreo heater, one click away.</strong><br>
A native Mac menu bar app for room temperature, Eco controls and heating activity.</p>

<p align="center">
  <a href="https://github.com/dleclere/DrePilot/releases/download/v1.7.1/DrePilot-1.7.1.zip"><strong>Download for Mac</strong></a> &nbsp; · &nbsp;
  <a href="https://dleclere.github.io/DrePilot/">Try the demo</a> &nbsp; · &nbsp;
  <a href="Documentation/Guide.md">User guide</a> &nbsp; · &nbsp;
  <a href="https://github.com/dleclere/DrePilot/releases">Release notes</a>
</p>

<p align="center">macOS 14+ &nbsp; · &nbsp; Apple silicon and Intel &nbsp; · &nbsp; SwiftUI &nbsp; · &nbsp; <a href="LICENSE">MIT License</a></p>

<p align="center">
  <img src="docs/assets/preview.webp" width="68%" alt="DrePilot window with a 21.1°C Eco target, three heat levels, fan and heater settings">
  &nbsp;
  <img src="docs/assets/menu.webp" width="27%" alt="Menu bar panel showing a 19.4°C room and controls to adjust the Eco target">
</p>

## Install DrePilot

1. [Download DrePilot 1.7.1](https://github.com/dleclere/DrePilot/releases/download/v1.7.1/DrePilot-1.7.1.zip), unzip it if needed and drag **DrePilot** to **Applications**. If you’re upgrading, quit the previous version first.
2. Launch DrePilot from Applications and click the **three heat waves** in the menu bar. DrePilot starts without a window or Dock icon.
3. Choose **Open DrePilot**. Select **Try offline preview** to explore with simulated readings, or sign in with the Dreo account you used to pair your heater. For UK accounts, choose **Europe (UK / EU)**.

The app is **Developer ID signed and notarized by Apple**. The [release](https://github.com/dleclere/DrePilot/releases/tag/v1.7.1) includes a SHA-256 checksum for the ZIP. If macOS asks for Keychain access after an upgrade, check that the request comes from DrePilot before approving it.

**Compatibility** &nbsp; Tested with the **Dreo Atom 316S (DR-HSH006S)**. Other heaters may appear, but their capabilities vary. Live controls need an internet connection and Dreo’s cloud service. No external thermometer or Home Assistant server is required.

## What you can do

| Feature | How it works |
| --- | --- |
| Menu bar controls | See the room temperature, change the Eco target or turn off the heater without switching apps. Starting the heater requires confirmation. |
| Heating indicator | The waves turn orange when the heater reports an active element. They return to neutral when the element rests or the reading gets stale. |
| Full controls | Choose Eco, H1–H3 or fan only. Adjust the target in whole degrees Celsius or fine 1°F steps. Changes appear immediately and roll back on failure. |
| Timers and alerts | Set a supported heater countdown or a Mac timer. Enable alerts for a rapid temperature drop or a cold room. |
| Local history | Explore up to seven days of readings on your Mac. Compare them with an optional Home Assistant sensor, web feed or file. |

<p align="center">
  <img src="docs/assets/history.webp" width="48%" alt="Temperature graph comparing the room, Eco target and optional sensor">
  &nbsp;
  <img src="docs/assets/comfort.webp" width="48%" alt="Sleep timer, alerts and menu bar settings">
</p>

### Make the menu bar yours

- In **Timer &amp; alerts → Mac display**, enable the room temperature and choose whether to open DrePilot at login.
- For the orange heating indicator, choose **Device → Connect Dreo Home**. The optional second sign-in enables activity reports and extra controls on the Atom 316S. Cloud updates can take a moment.
- Close the window to keep DrePilot in the menu bar. A Mac timer needs DrePilot running on an awake, online Mac. A confirmed heater countdown runs on the heater itself.

**Quitting DrePilot does not turn off the heater.** Stay present, follow the heater manual and check the appliance if a request is unconfirmed.

## Privacy and support

DrePilot connects to Dreo’s services and can store session tokens in macOS Keychain. It never saves your password. Temperature history stays on your Mac and can be cleared per heater. The website demo uses simulated data.

See the [user guide](Documentation/Guide.md) for pairing, troubleshooting and external sensor formats. When [reporting an issue](https://github.com/dleclere/DrePilot/issues), include the app version, macOS version and heater model. Remove account details, tokens, serial numbers and device identifiers.

## Build from source

Use a Mac with Xcode and Swift 5.10 or later. The app has no third-party runtime dependencies.

```sh
git clone https://github.com/dleclere/DrePilot.git
cd DrePilot
swift test
Scripts/build.sh
open dist/DrePilot.app
```

For the signed ZIP release, export the **Developer ID** app from Xcode after notarization. Place that exact stapled app at `dist/DrePilot.app` and run `Scripts/package-zip.sh`. It checks the version, both architectures, signature, stapled ticket and Gatekeeper assessment after extraction, then creates the SHA-256 checksum.

`Scripts/package.sh` builds both architectures, creates a drag-and-drop DMG and verifies an extracted copy. It uses [uv](https://docs.astral.sh/uv/) to run a pinned version of dmgbuild. By default the app is signed locally. For a notarized distribution, set `SIGNING_IDENTITY` to a Developer ID Application identity and `NOTARY_PROFILE` to an existing notarytool Keychain profile before packaging.

The [SwiftUI app](Sources/DrePilot) uses [ThermalCore](Sources/ThermalCore) for cloud communication, device state and history. The [product site](docs) is static and needs no build step.

## License and credits

DrePilot is an independent project released under the [MIT License](LICENSE). It is unaffiliated with Dreo.

The integration follows [pydreo-cloud](https://pypi.org/project/pydreo-cloud/1.0.0/), [hass-dreoverse](https://github.com/dreo-team/hass-dreoverse) and [pydreo-community](https://pypi.org/project/pydreo-community/1.14.0/). Their [MIT notices](Resources) are included in every app bundle.
