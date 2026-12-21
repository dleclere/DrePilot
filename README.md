<p align="center">
  <a href="https://dleclere.github.io/DrePilot/"><img src="docs/assets/icon.png" width="108" height="108" alt="DrePilot app icon"></a>
</p>

<h1 align="center">DrePilot</h1>

<p align="center"><strong>Control your Dreo heaters and fans from the Mac menu bar.</strong><br>
DrePilot is a free, open-source macOS app for checking room temperature, adjusting heater Eco mode and controlling standalone fans.</p>

<p align="center">
  <a href="https://github.com/dleclere/DrePilot/releases/download/v1.9.0/DrePilot-1.9.0.zip"><strong>Download DrePilot 1.9.0 for Mac</strong></a> &nbsp; · &nbsp;
  <a href="https://dleclere.github.io/DrePilot/#demo">Try the demo</a> &nbsp; · &nbsp;
  <a href="Documentation/Guide.md">User guide</a> &nbsp; · &nbsp;
  <a href="https://github.com/dleclere/DrePilot/releases">Release notes</a>
</p>

<p align="center">
  <strong>Signed with Developer ID · Notarized by Apple</strong><br>
  macOS 14+ &nbsp; · &nbsp; Apple silicon and Intel &nbsp; · &nbsp; <a href="LICENSE">MIT License</a>
</p>

<p align="center">
  <a href="docs/assets/preview.webp"><img src="docs/assets/overview.webp" width="100%" alt="DrePilot heater controls on Mac with the Eco temperature dial, menu bar controls and a desktop widget"></a>
</p>

<p align="center"><sub>Heater screenshots from 1.8.4 · Sample readings · <a href="https://dleclere.github.io/DrePilot/#features">Explore the gallery</a></sub></p>

## Install DrePilot

1. [Download the Mac app](https://github.com/dleclere/DrePilot/releases/download/v1.9.0/DrePilot-1.9.0.zip). If you see a ZIP file in Downloads, double-click it to extract **DrePilot**.
2. If you’re upgrading, quit the previous version. Drag **DrePilot** into **Applications** and open it.
3. Click the **three heat waves** in the menu bar and choose **Sign In**. DrePilot starts in the menu bar without a window or Dock icon.
4. Choose **Try offline preview** to explore with simulated readings, or sign in with the Dreo account you used to pair your device. For UK accounts, choose **Europe (UK / EU)**.

### Illustrated setup guides

- [Control a Dreo smart heater from your Mac](https://dleclere.github.io/DrePilot/dreo-heater-mac.html) — connect your account, switch rooms, adjust the heat, set timers and add widgets.
- [Control a Dreo fan from your Mac](https://dleclere.github.io/DrePilot/dreo-fan-mac.html) — choose a fan, switch modes and adjust speed and oscillation.
- [Set up the Dreo Atom 316S (DR-HSH006S)](https://dleclere.github.io/DrePilot/dreo-atom-316s-mac.html) — enable the extra Dreo Home connection for the orange heating indicator.

**Upgrading from 1.7.0?** The signing identity changed in 1.7.1. macOS may ask for permission to restore each saved Dreo session from Keychain. Check that the request comes from DrePilot before approving it. If your readings are already updating, no action is needed.

<details>
<summary>Verify the download and Apple notarization (optional)</summary>

To check the ZIP, save the [SHA-256 checksum file](https://github.com/dleclere/DrePilot/releases/download/v1.9.0/DrePilot-1.9.0.zip.sha256) alongside the original ZIP in Downloads. Run these commands in Terminal.

```sh
cd ~/Downloads
shasum -a 256 -c DrePilot-1.9.0.zip.sha256
```

The expected result is `DrePilot-1.9.0.zip: OK`.

To check the installed app with macOS Gatekeeper, run the following command.

```sh
spctl --assess --type execute --verbose=2 /Applications/DrePilot.app
```

If you installed DrePilot in your personal Applications folder, use `~/Applications/DrePilot.app` instead. Gatekeeper should report `accepted` and `source=Notarized Developer ID`. The app includes Apple’s notarization ticket.

</details>

**Compatibility** &nbsp; DrePilot finds smart heaters and fans paired with your Dreo Home account. Available modes and switches depend on the model and firmware. Tested with the **Dreo Atom 316S (DR-HSH006S)**. Live controls need an internet connection and Dreo’s cloud service. No external thermometer or Home Assistant server is required.

### Heater and fan support

DrePilot 1.9.0 includes standalone fans and a **Devices** picker for homes with both heaters and fans. Try **Offline preview → Devices → Bedroom fan** to explore a simulated 12-speed tower fan.

<p align="center"><img src="docs/assets/tower-fan.png" width="70%" alt="DrePilot standalone tower fan controls"></p>

| Device family | Available when Dreo reports support |
| --- | --- |
| Space heaters and heater/fan combinations | Power, Eco temperature, heat levels, fan-only mode, fan speeds, oscillation and panel switches |
| Tower, pedestal and circulation fans | Power, native speed levels, presets, oscillation switches or direction choices |
| Ceiling fans, including RGB-light models | Power, speeds, presets and the main light switch |
| Misting fans and evaporative coolers | Fan power, speed, presets and oscillation |

The app reads each device’s settings from Dreo’s cloud. [Dreo’s fan integration](https://github.com/dreo-team/hass-dreoverse/blob/86327d5547b7dd759db51df842acb14d1b154717/custom_components/dreo/fan.py) describes the fan families and control fields. Coverage beyond the Atom 316S is based on simulated device profiles. A particular model or firmware may expose only some controls. The optional extra Dreo Home connection remains specific to DR-HSH006S. See [using a fan](Documentation/Guide.md#control-a-fan) for details.

## What you can do

| Feature | How it works |
| --- | --- |
| Menu bar controls | Click the icon for the quick device panel. See the room temperature, adjust the Eco target or turn off the heater. Switch between Eco, heat levels and Fan, and adjust supported fan speeds directly in the panel. Starting the heater requires confirmation. |
| Heating indicator | On the Atom 316S, connect Dreo Home to turn the waves orange when the heater reports an active element. They return to neutral when the element rests or the reading gets stale. |
| Full controls | Choose Eco, H1–H3 or fan only. Adjust the target in whole degrees Celsius or fine 1°F steps. Changes appear immediately and roll back on failure. |
| Timers and alerts | Set a supported heater countdown or a Mac timer. Enable alerts for a rapid temperature drop or a cold room. |
| Local history | Explore up to seven days of readings on your Mac. Compare them with an optional Home Assistant sensor, web feed or file. |

### Menu bar controls

<p align="center">
  <a href="docs/assets/menu.webp"><img src="docs/assets/menu.webp" width="35%" alt="Eco quick panel with a room picker, power switch, active heating indicator and 21.1°C target"></a>
  &nbsp;
  <a href="docs/assets/menu-fan.webp"><img src="docs/assets/menu-fan.webp" width="35%" alt="Fan mode in Dark Mode with speed F2 selected"></a>
  &nbsp;
  <a href="docs/assets/menu-shortcuts.webp"><img src="docs/assets/menu-shortcuts.webp" width="24%" alt="Right-click menu with Advanced Controls, Refresh, Settings and Quit DrePilot"></a>
</p>

- Click the heat waves to change mode. In **Eco**, use − and + to adjust the target. In **Fan**, pick F1, F2 or F3 on supported heaters.
- Right-click or Control-click the menu bar icon for **Advanced Controls**, **Refresh**, **Settings…** and **Quit DrePilot**. Open Settings here or press **⌘,** to choose whether to show room temperature or open DrePilot at login.
- Press **⌘O** from the quick panel for Advanced Controls. If you have more than one device, click the device name to switch between them.
- For the orange heating indicator, choose **Device → Connect Dreo Home**. The optional second sign-in enables activity reports and extra controls on the Atom 316S. Cloud updates can take a moment.
- Close the window to keep DrePilot in the menu bar. A Mac timer needs DrePilot running on an awake, online Mac. A confirmed heater countdown runs on the heater itself.

**Quitting DrePilot does not turn off the heater.** Stay present, follow the heater manual and check the appliance if a request is unconfirmed.

### Desktop and Notification Centre widgets

<p align="center">
  <a href="docs/assets/widgets.webp"><img src="docs/assets/widgets.webp" width="100%" alt="DrePilot widgets in all three sizes, showing a room temperature of 19.4°C, the Eco target, a heater timer and the 24-hour room temperature chart"></a>
</p>

Open DrePilot once, then search for **DrePilot** in **Edit Widgets**.

- [Small](docs/assets/widget-small.webp) shows the last confirmed room reading and mode.
- [Medium](docs/assets/widget-medium.webp) adds the timer and shows whether the Mac or the heater runs it.
- [Large](docs/assets/widget-large.webp) adds a 24-hour chart. Click the chart to open History or the rest of the widget to open Controls.

macOS schedules widget updates. Check the **Read** time to see when the heater last reported. [Widget setup and privacy](Documentation/Guide.md#desktop-and-notification-centre-widgets)

### Advanced Controls

<p align="center">
  <a href="docs/assets/history.webp"><img src="docs/assets/history.webp" width="48%" alt="History in Dark Mode comparing the room, Eco target and optional thermometer over 24 hours"></a>
  &nbsp;
  <a href="docs/assets/comfort.webp"><img src="docs/assets/comfort.webp" width="48%" alt="Timer and alerts with a 30-minute heater countdown, room thermometer and two Mac alerts"></a>
</p>

Use **History** to see how quickly a room warms up. In **Timer &amp; alerts**, set a countdown or choose when your Mac should alert you. Open [Device](docs/assets/device.webp) to check the Dreo Home connection and heating element status.

## Privacy and support

DrePilot connects to Dreo’s services and can store session tokens in macOS Keychain. It never saves your password to disk. Optional [automatic renewal](Documentation/Guide.md#reconnecting-and-renewing-your-session) keeps a password-equivalent key in memory until you turn renewal off, quit or sign out. Temperature history stays on your Mac and can be cleared per device. The website demo uses simulated data.

See the [user guide](Documentation/Guide.md) for pairing, troubleshooting and external sensor formats, and [GitHub Issues](https://github.com/dleclere/DrePilot/issues) for support. When [reporting an issue](https://github.com/dleclere/DrePilot/issues), include the app version, macOS version and device model. Remove account details, tokens, serial numbers and device identifiers.

## Build from source

Use Xcode 26 or later to build with the macOS 26 SDK. The app runs on macOS 14 or later and has no third-party runtime dependencies. The build script signs the app locally by default. For the Apple-notarized app, use the [official release](https://github.com/dleclere/DrePilot/releases/tag/v1.9.0).

```sh
git clone https://github.com/dleclere/DrePilot.git
cd DrePilot
swift test
Scripts/build.sh
open dist/DrePilot.app
```

The [SwiftUI app](Sources/DrePilot) uses [ThermalCore](Sources/ThermalCore) for cloud communication, device state and history. The [product site](docs) is static and needs no build step.

The default ad-hoc build can run the main app. To enable shared readings in the [WidgetKit extension](Widgets), set `SIGNING_IDENTITY` to your Developer ID Application identity when running `Scripts/build.sh`. The script uses the signing team’s macOS app group for both bundles. The extension receives no account tokens and has no network entitlement.

### Packaging for maintainers

For a **ZIP release**, export the Developer ID app from Xcode after notarization. Place the exported app with its stapled ticket at `dist/DrePilot.app` and run `Scripts/package-zip.sh`. It checks the version, both architectures, signature, stapled ticket and Gatekeeper assessment after extraction, then creates the SHA-256 checksum.

In the GitHub download, choose **Settings → Check for Updates** to check for a newer stable release. Installation remains manual. The release script checks the published bundle identifier and Developer ID team and tests the extracted app against the existing installation’s code signing requirement. To verify a newer build against a specific previous app, run the following command.

```sh
UPGRADE_PREVIOUS_APP="$HOME/Applications/DrePilot.app" REQUIRE_UPGRADE_VERSION_CHANGE=1 Scripts/package-zip.sh
```

For an **optional DMG**, `Scripts/package.sh` builds both architectures and verifies an extracted copy. It uses [uv](https://docs.astral.sh/uv/) to run a pinned version of dmgbuild. To sign and notarize the DMG, set `SIGNING_IDENTITY` to a Developer ID Application identity and `NOTARY_PROFILE` to an existing notarytool Keychain profile before packaging.

## License and credits

DrePilot is an independent project released under the [MIT License](LICENSE). It is unaffiliated with Dreo.

The integration follows [pydreo-cloud](https://pypi.org/project/pydreo-cloud/1.0.0/), [hass-dreoverse](https://github.com/dreo-team/hass-dreoverse) and [pydreo-community](https://pypi.org/project/pydreo-community/1.14.0/). Their [MIT notices](Resources) are included in every app bundle.
