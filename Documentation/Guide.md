# DrePilot user guide

DrePilot is an independent Mac app for controlling Dreo smart heaters and fans through Dreo’s cloud service. It runs on macOS 14 or later on Intel and Apple silicon Macs.

DrePilot 1.9.0 adds standalone fan controls and the **Devices** picker. Earlier versions call the picker **Heaters**.

## Get started

For a walkthrough with screenshots, see [How to control a Dreo heater from your Mac](https://dleclere.github.io/DrePilot/dreo-heater-mac.html). The separate [Atom 316S guide](https://dleclere.github.io/DrePilot/dreo-atom-316s-mac.html) covers the optional connection for heating activity.

1. Pair your heater or fan with Dreo Home on your phone.
2. Launch DrePilot. Click the heat waves in the menu bar and choose **Sign In**. In earlier versions, choose **Open Window** or **Open DrePilot**. Use your Dreo email and password. For a UK or EU account, choose **Europe (UK / EU)**. **Automatic** starts with the US service.
3. If you have multiple devices, click the device name in the quick panel or **Devices** in the full window. For devices with matching names, the last four characters of the device identifier help tell them apart. Finish or cancel a Mac timer before switching. Choose **Find devices** in the full window to check for newly paired devices.

**Try offline preview** lets you explore with simulated readings and controls. Choose **Devices → Bedroom fan** to try a tower fan or **Living room** to return to the heater. Preview changes stay in memory and cannot operate a real appliance.

To restore your session on the next launch, select **Keep me signed in using Keychain**. You can also enable **Settings → Open DrePilot at login**. Live readings and alerts require DrePilot to be running and the Mac to be awake and online.

### Reconnecting and renewing your session

DrePilot 1.8.1 checks for fresh readings when your Mac wakes or switches networks. While disconnected, the menu bar hides the temperature and heating indicator. The app retries discovery if it could not find your device at launch. It checks both connections again without replaying your last command. Check the reported settings before repeating a change.

**Renew automatically until I quit** is optional and off by default. Choose it separately when signing in to DrePilot and when connecting Dreo Home. If Dreo rejects a read twice, the app can sign in again using a reusable password-derived key held in memory. This key is as sensitive as a password. It is never written to disk by DrePilot. Use **Settings → Turn Off Automatic Renewal** to discard both keys. Quitting or signing out also discards them.

**Keep me signed in using Keychain** saves only a session token. After a restart, DrePilot can use a saved token until Dreo rejects it. When prompted, click **Sign In** in the quick panel or open **Advanced Controls** to sign in. If just the extra controls expire, go to **Device → Connect Dreo Home…**. If your login keychain was locked, unlock it and choose **Retry Keychain** on the sign-in screen.

### Checking for signed updates

In direct downloads from 1.8.1, open **Settings → Check for Updates** to check the latest public GitHub release. This check runs only when you request it and sends no heater or Dreo account details. If an update is available, open the release, download and expand the ZIP, quit DrePilot, and replace the existing app in the same Applications folder. Check for a running Mac timer before quitting. The Mac App Store handles updates for its own builds.

**Upgrading from 1.7.0?** The signing identity changed in 1.7.1. macOS may ask for permission to restore each saved Dreo session from Keychain. Check that the request comes from DrePilot before approving it. If your readings are already updating, no action is needed.

## Get around the Mac app

DrePilot follows your Mac’s Light, Dark or Auto appearance. On macOS 26 and later, the toolbar and action buttons use Liquid Glass. Earlier supported versions use standard Mac controls.

Choose a page in the toolbar, or use the page menu when the window is narrow. Press **⌘1** for Controls, **⌘2** for History, **⌘3** for Timer & alerts or **⌘4** for Device. **⌘R** refreshes the selected device. **⌘W** closes the window and leaves DrePilot running in the menu bar.

Right-click or Control-click the menu bar icon and choose **Settings…**, click the gear in the window toolbar, or press **⌘,** to open **Settings**. You can change login and display preferences here. When connected, choose **Sign Out…** in Settings to leave your account. Signing out cancels any Mac timer.

In the offline preview, choose **Exit Preview** at the bottom of the main window to return to sign-in. Preview changes are temporary.

## Control your heater

Open **Controls** to turn the heater on or off and choose from the reported heat levels, Eco and Fan only. Confirm before turning it on and make sure the area around the heater is clear. In Eco, use the temperature controls to adjust the target. **Fine · 1°F** gives steps of about 0.56°C and **Whole °C** gives one-degree steps.

Available switches appear below the modes. Changing child lock requires confirmation. While locked, unlock the heater or request power off before changing other settings.

Changes appear immediately while DrePilot syncs. If Dreo does not confirm a change, DrePilot restores the last reported value and shows a warning. Check the heater directly if power off remains unconfirmed. Closing the window or quitting DrePilot does not switch the heater off.

## Control a fan

See the [illustrated Dreo fan setup guide](https://dleclere.github.io/DrePilot/dreo-fan-mac.html) for the new controls.

Choose the fan from **Devices**. The menu bar changes to a fan icon. Click it to change power, choose a preset, adjust speed by one level or change oscillation. In **Advanced Controls**, drag the slider to move several levels at once. The number shows the fan’s own speed level. Open **Device** to check the available range and settings.

- **Speed** uses the range reported by that fan. If only a speed reading is available, DrePilot shows it without offering adjustments.
- **Mode** lists the fan’s presets. For example, a fan may offer Normal, Natural, Sleep and Auto. Auto on a fan has no heater thermostat controls.
- **Oscillation** may appear as a switch or a list of directions. Some models make it available only in certain modes. A ceiling fan may offer a separate light switch.
- **Timer** lets your Mac send an off request. Leave DrePilot open and the Mac awake, online and signed in. Cancel the Mac timer before selecting another device.
- **Temperature** appears when Dreo supplies a room reading and a known unit. A fan without a temperature sensor can still report speed and mode.

DrePilot works with devices that Dreo exposes to its cloud integration. If a control is missing, check the device in Dreo Home. Some settings, including lighting effects and mist levels, still require Dreo Home. Fans use the regular DrePilot sign-in.

## Use the menu bar

Click the heat waves or fan icon in the macOS menu bar for the quick panel. Use the switch next to the device name to change power. Switching off sends a request immediately. Switching on asks for confirmation.

While the heater is on, choose a mode directly below the room temperature. The Atom 316S offers **Eco**, **H1**, **H2**, **H3** and **Fan**. In Eco, use **−** and **+** to adjust the target. In Fan, choose **F1**, **F2** or **F3** if Dreo Home reports fan speed support. The panel stays open as you switch modes. If Dreo doesn’t confirm a change, the previous reported mode returns and the panel shows a warning.

Hover over the icon to see the selected device’s name and status. Right-click or Control-click the icon for **Advanced Controls**, **Refresh**, **Settings…** and **Quit DrePilot**. Choose **Advanced Controls** or press **⌘O** while the quick panel is open. Opening DrePilot again from Finder or Spotlight also brings up the full window. Closing the window leaves the menu bar app running. To show the room temperature to the left of the icon, enable **Settings → Show room temperature in menu bar**.

The waves turn orange and the tooltip includes **Heating** when a recent Dreo Home reading confirms an active heating element. With **Differentiate Without Color** enabled in macOS, the icon also changes to a flame. The waves remain neutral when the element is idle or activity is unavailable. Eco can stay on while the element is idle.

## Desktop and Notification Centre widgets

Open the signed DrePilot app once, then search for **DrePilot** in the Mac widget gallery.

- On the desktop, Control-click the wallpaper and choose **Edit Widgets**. Drag a widget to the spot you want.
- For Notification Centre, click the date and time in the menu bar, scroll down to **Edit Widgets** and drag the widget into Notification Centre.

You can use both at once. See [Apple’s widget instructions](https://support.apple.com/en-gb/guide/mac-help/mchl52be5da5/mac) for resizing and moving widgets.

| Size | What it shows |
| --- | --- |
| Small | Room temperature, mode and Eco target or fan speed when available |
| Medium | Room temperature beside the target, speed or mode, plus the source and end time of an active off timer |
| Large | The medium layout with a 24-hour room temperature chart and the recorded low and high |

Click the widget to open **Controls**. Click the chart on a large widget to open **History**. Widgets follow the device selected in DrePilot. For a standalone fan, the widget shows its confirmed speed and mode. A chart appears only when temperature history is available.

The timestamp is the last confirmed reading. **Mac** marks a timer that needs the app to stay open. **Heater** marks a confirmed device countdown. Keep DrePilot running for updates. macOS schedules widget refreshes, so a recent change may appear in the app first. The widget schedules an expired state after 30 minutes without a new reading. Check the app or the device itself for current power and timer status.

Widgets use a small shared file on this Mac containing the device name, readings, mode, timer and a summary of local room history. The widget has no Dreo credentials or network access. Signing out clears the file and requests a widget refresh. The gallery uses sample data.

## Optional Dreo Home connection

Choose **Device → Connect Dreo Home…** and sign in with the account paired with your heater. Enter your details only in the app. Select **Keep this extra session in Keychain** if you want to stay connected after you quit.

You can try this connection with any paired heater. When you select a heater, DrePilot checks its serial number and model against your Dreo Home account. It reads the settings without changing them. You can switch heaters without signing in again while that session is valid.

After a match, DrePilot checks each extra feature individually. **Device** shows the readings and controls it can confirm from what your heater reports. These can include heating activity, temperature calibration, open-window detection, fan speeds and a sleep timer. Calibration can affect how your heater maintains room temperature. If the heater reports a speed outside the usual F1–F3 controls but gives no speed range, DrePilot shows the reading without offering a speed change.

The diagnostics panel can also show faults, cooldown, schedules, timers, Wi-Fi signal and firmware versions. Schedules and power-on timers are read-only.

Disconnecting leaves the heater’s settings in place. Standard controls remain available if the extra sign-in fails.

## Timers and Mac alerts

In **Timer & alerts**, choose a sleep timer from 1 to 719 minutes. The heading tells you whether the Mac or the heater runs it. If the link to Dreo Home is out of date, press **⌘R** to check the existing countdown before making changes. The heater must be online, on and unlocked. When the heater supports its own countdown, **Start heater timer** requests it. Wait for confirmation and check the reported timer before quitting.

**Start Mac timer** sends one off request when the timer is due. Keep DrePilot running and signed in on an awake, online Mac. Quitting or signing out cancels the timer. A request more than a minute overdue is skipped. Check the heater if power off is unconfirmed.

Optional **Mac alerts** can warn about a possible open window after a drop of at least 2°C within five minutes in Heat or Eco, or a room temperature of 5°C or below. Allow notifications in macOS for desktop banners. Alerts never start heating. The heater’s own open-window setting is under **Device** when available.

## History and an optional thermometer

**History** shows local readings over 1 hour, 24 hours or 7 days. The solid line shows room temperature, the dashed line shows the Eco target and the dotted line shows an optional thermometer. Gaps indicate unavailable readings.

Move the pointer over the graph to inspect a reading. Click or drag to select one, then use **←** and **→** to step through the readings. **Clear history…** removes the selected heater’s saved readings. New readings continue to accumulate.

To compare a second sensor, choose **Timer & alerts → Add a thermometer…**. Use a local file, a trusted HTTPS temperature feed or an HTTP endpoint on this Mac. A Home Assistant entity state URL can use an optional bearer token. A file can contain a number in °C or JSON such as the following.

```json
{"temperature": 20.5, "unit": "C"}
```

The optional sensor is read about once a minute for this session and appears in History. It never controls the heater. Disconnect it in **Timer & alerts** when finished.

## Troubleshooting and privacy

- Use **⌘R** to refresh. If a paired device is missing, check its Wi-Fi connection and the Dreo account, then choose **Find devices**.
- If readings look stale, check the device and Dreo service connection. DrePilot polls while running and backs off after errors. It does not automatically resend unconfirmed commands.
- If macOS requests Keychain access, check that the prompt is for DrePilot. The app does not save passwords. The two optional saved session tokens use separate Keychain entries. Signing out removes saved sessions when Keychain access succeeds.
- History stays on this Mac in `~/Library/Application Support/DrePilot` and survives sign-out. Use **Clear history…** to remove the selected device’s readings. External sensor sources and tokens are held for the current session.

Follow the device manual and use the appliance’s controls whenever its reported state is uncertain.
