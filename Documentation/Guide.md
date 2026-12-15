# DrePilot user guide

DrePilot is an independent Mac app for controlling a Dreo heater through Dreo’s cloud service. It runs on macOS 14 or later on Intel and Apple silicon Macs.

## Get started

1. Pair your heater with Dreo Home on your phone.
2. Open DrePilot and sign in with the same Dreo email and password. For a UK or EU account, choose **Europe (UK / EU)**. **Automatic** starts with the US service.
3. If you have more than one heater, choose **Heaters** beside the connection status and select a device. Use **Find heaters** if yours is missing.

**Try offline preview** lets you explore with simulated readings and controls. It cannot operate a heater.

To restore your session on the next launch, select **Keep me signed in using Keychain**. You can also enable **Timer & alerts → Mac display → Open DrePilot at login**. Live readings and alerts require DrePilot to be running and the Mac to be awake and online.

## Get around the Mac app

DrePilot follows your Mac’s Light, Dark or Auto appearance. On macOS 26 and later, the toolbar and action buttons use Liquid Glass. Earlier supported versions use standard Mac controls.

Choose a page in the toolbar, or use the page menu when the window is narrow. Press **⌘1** for Controls, **⌘2** for History, **⌘3** for Timer & alerts or **⌘4** for Device. **⌘R** refreshes the heater. **⌘W** closes the window and leaves DrePilot running in the menu bar.

The button next to Refresh exits the offline preview. When connected, it asks you to confirm before signing out.

## Control your heater

Open **Controls** to turn the heater on or off and choose Eco, H1–H3 or Fan only where supported. Confirm before turning it on and make sure the area around the heater is clear. In Eco, use the temperature controls to adjust the target. **Fine · 1°F** gives steps of about 0.56°C and **Whole °C** gives one-degree steps.

Available switches appear below the modes. Changing child lock requires confirmation. While locked, unlock the heater or request power off before changing other settings.

Changes appear immediately while DrePilot syncs. If Dreo does not confirm a change, DrePilot restores the last reported value and shows a warning. Check the heater directly if power off remains unconfirmed. Closing the window or quitting DrePilot does not switch the heater off.

## Use the menu bar

Click the heat waves in the macOS menu bar for the selected heater’s room temperature, mode and any active off timer. In Eco, use **−** and **+** to adjust the target. **Turn off** sends a request immediately. **Turn on…** asks for confirmation.

Choose **Open DrePilot** for the full window or **Quit DrePilot** to exit. Closing the window leaves the menu bar app running. To show the room temperature beside the icon, enable **Timer & alerts → Mac display → Room temperature in menu bar**.

The waves turn orange when a recent Dreo Home reading reports an active heating element. They remain neutral when the element is idle or activity is unavailable. Eco can stay on while the element is idle.

## Optional Dreo Home connection

For the Atom 316S, open **Device → Connect Dreo Home…** to enable extra controls and diagnostics. This community integration uses a separate sign-in and checks that the account contains the same DR-HSH006S heater. Enter credentials only in the app. Select **Keep this extra session in Keychain** to restore it later.

Depending on the heater and firmware, the connection can provide fan speeds F1–F3, calibration from −2°C to +2°C, the heater’s open-window detection setting and a heater sleep timer. Calibration changes the heater’s reported room temperature and can affect thermostat behavior. **Device** also shows reported element activity, faults, cooldown, schedules, timers and network or firmware details where available. Schedules and power-on timers are read-only.

Disconnecting leaves the heater’s settings in place. Standard controls remain available if the extra sign-in fails.

## Timers and Mac alerts

In **Timer & alerts**, choose a sleep timer from 1 to 719 minutes. The heater must be online, on and unlocked. When the heater supports its own countdown, **Start heater timer** requests it. Wait for confirmation and check the reported timer before quitting.

**Start Mac timer** sends one off request when the timer is due. Keep DrePilot running and signed in on an awake, online Mac. Quitting or signing out cancels the timer. A request more than a minute overdue is skipped. Check the heater if power off is unconfirmed.

Optional **Mac alerts** can warn about a possible open window after a drop of at least 2°C within five minutes in Heat or Eco, or a room temperature of 5°C or below. Allow notifications in macOS for desktop banners. Alerts never start heating. The heater’s own open-window setting is under **Device** when available.

## History and an optional thermometer

**History** shows local room readings over 1 hour, 24 hours or 7 days. Move the pointer over the graph to inspect a reading, or click and drag to keep a reading selected when the pointer leaves. Gaps indicate unavailable readings. **Clear history…** removes the selected heater’s saved readings. New readings continue to accumulate.

To compare a second sensor, choose **Timer & alerts → Add a thermometer…**. Use a local file, a trusted HTTPS temperature feed or an HTTP endpoint on this Mac. A Home Assistant entity state URL can use an optional bearer token. A file can contain a number in °C or JSON such as the following.

```json
{"temperature": 20.5, "unit": "C"}
```

The optional sensor is read about once a minute for this session and appears in History. It never controls the heater. Disconnect it in **Timer & alerts** when finished.

## Troubleshooting and privacy

- Use **⌘R** to refresh. If the heater is missing, check its Wi-Fi connection and the Dreo account, then choose **Find heaters**.
- If readings look stale, check the heater and Dreo service connection. DrePilot polls while running and backs off after errors. It does not automatically resend unconfirmed commands.
- If macOS requests Keychain access, check that the prompt is for DrePilot. The app does not save passwords. The two optional saved session tokens use separate Keychain entries. Signing out removes saved sessions when Keychain access succeeds.
- History stays on this Mac in `~/Library/Application Support/DrePilot` and survives sign-out. Use **Clear history…** to remove the selected heater’s readings. External sensor sources and tokens are held for the current session.

Follow the heater manual and use the appliance’s controls whenever its reported state is uncertain.
