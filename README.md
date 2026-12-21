<p align="center">
  <a href="https://dleclere.github.io/DrePilot/"><img src="docs/assets/icon.png" width="108" height="108" alt="DrePilot app icon"></a>
</p>

<h1 align="center">DrePilot</h1>

<p align="center">Control your Dreo heater or fan from the menu bar on your Mac.</p>

<p align="center">
  <a href="https://github.com/dleclere/DrePilot/releases/download/v1.10.0/DrePilot-1.10.0.zip"><strong>Download DrePilot 1.10.0 for Mac</strong></a> &nbsp; · &nbsp;
  <a href="https://dleclere.github.io/DrePilot/#demo">Try it in your browser</a> &nbsp; · &nbsp;
  <a href="Documentation/Guide.md">User guide</a> &nbsp; · &nbsp;
  <a href="https://github.com/dleclere/DrePilot/releases">What’s new</a>
</p>

<p align="center">
  Free &nbsp; · &nbsp; macOS 14 or later &nbsp; · &nbsp; Apple silicon and Intel
</p>

<p align="center">
  <a href="docs/assets/preview.webp"><img src="docs/assets/overview.webp" width="100%" alt="DrePilot heater controls on Mac with the Eco temperature dial, menu bar controls and a desktop widget"></a>
</p>

<p align="center"><sub>Heater controls in 1.8.4 with sample readings</sub></p>

## Will it work with my device?

If you already use Dreo Home on your phone, sign in to DrePilot with the same account. It looks for your smart heaters and fans through Dreo’s service, so you’ll need an internet connection.

I built and tested DrePilot with my **Dreo Atom 316S heater (DR-HSH006S)**. Other heaters and fans have only been tested in simulation so far. The controls you see will depend on your model.

| Device | Controls the app can show |
| --- | --- |
| Space heaters and heater/fan combinations | Power, Eco target, heat levels, fan-only mode, fan speeds, oscillation and panel switches |
| Tower, pedestal and circulation fans | Power, speed levels, presets and oscillation, including direction where available |
| Ceiling fans, including RGB-light models | Power, speeds, presets and the main light switch |
| Misting fans and evaporative coolers | Fan power, speed, presets and oscillation |

You can try both a heater and a fan without an account. Choose **Try offline preview** on the sign-in screen.

## Install DrePilot

To control your own heater or fan, pair it in Dreo Home on your phone first.

1. [Download DrePilot for Mac](https://github.com/dleclere/DrePilot/releases/download/v1.10.0/DrePilot-1.10.0.zip). If you see a ZIP file in Downloads, double-click it.
2. Drag **DrePilot** into **Applications** and open it. If you’re updating, quit the old version before replacing it.
3. Look for **three heat waves** near the clock. DrePilot starts there, with no window or Dock icon. Click the waves and choose **Sign In**.
4. Enter your Dreo account details or choose **Try offline preview**. For a UK or EU account, select **Europe (UK / EU)**.

[Heater setup](https://dleclere.github.io/DrePilot/dreo-heater-mac.html) · [Fan setup](https://dleclere.github.io/DrePilot/dreo-fan-mac.html) · [Atom 316S heating indicator setup](https://dleclere.github.io/DrePilot/dreo-atom-316s-mac.html)

## Using the menu bar

**Click the icon** to change the temperature or fan speed. Click the device name to switch between rooms. DrePilot asks you to confirm before turning a heater on.

**Right-click the icon** for **Advanced Controls** and **Settings**. In Settings, choose whether to show the room temperature and open DrePilot at login.

<p align="center">
  <a href="docs/assets/menu.webp"><img src="docs/assets/menu.webp" width="35%" alt="Heater quick panel in Eco mode at 21.1°C"></a>
  &nbsp;
  <a href="docs/assets/menu-fan.webp"><img src="docs/assets/menu-fan.webp" width="35%" alt="Heater in Fan mode with speed F2 selected"></a>
  &nbsp;
  <a href="docs/assets/menu-shortcuts.webp"><img src="docs/assets/menu-shortcuts.webp" width="24%" alt="Right-click menu with Advanced Controls, Refresh, Settings and Quit DrePilot"></a>
</p>

### Heating

In **Eco**, use **−** and **+** to set the temperature. To see whether your heater is actually heating, choose **Device → Connect Dreo Home**. The waves turn orange when a recent reading confirms the element is on. They go grey when it’s resting or the reading is out of date.

You can try the extra connection with any paired heater. Once DrePilot matches it to the same heater in Dreo Home, it checks which readings and controls that heater reports, such as temperature calibration or a heater timer. Standalone fans use the regular sign-in.

<p align="center">
  <a href="docs/assets/device.webp"><img src="docs/assets/device.webp" width="70%" alt="DrePilot 1.10.0 offline preview showing the heater’s supported features, temperature calibration, open-window detection and heating activity"></a>
</p>

Open **History** to see how long the room took to warm up. You can look back over seven days or [compare readings with another thermometer](Documentation/Guide.md#history-and-an-optional-thermometer).

**Timer &amp; alerts** lets you set a countdown or get a notification if the room gets cold. A heater countdown runs on the heater once confirmed. For a Mac timer, keep DrePilot running and your Mac awake and online.

**Quitting DrePilot won’t turn off your heater.** Stay nearby, follow the heater manual and check the heater itself if DrePilot can’t confirm a change.

### Fans

Click the fan icon in the menu bar to change speed. In **Advanced Controls**, the slider lets you skip straight to the speed you want. You can also choose a mode or turn oscillation on and off if your fan supports it.

To try the fan below, choose **Try offline preview** on the sign-in screen, then **Devices → Bedroom fan**.

<p align="center">
  <a href="docs/assets/tower-fan.png"><img src="docs/assets/tower-fan.png" width="70%" alt="DrePilot offline preview with a 12-speed tower fan, mode presets and oscillation"></a>
</p>

[Fan controls in the user guide](Documentation/Guide.md#control-a-fan) · [Screenshot gallery](https://dleclere.github.io/DrePilot/#features)

### Desktop and Notification Centre widgets

Open DrePilot once, then search for it in **Edit Widgets**. The small widget shows the temperature or fan speed. Choose medium to see a timer or large for a 24-hour temperature chart when readings are available.

Widgets can take a little while to update. Check the **Read** time to see how recent the reading is. [How to add a widget](Documentation/Guide.md#desktop-and-notification-centre-widgets)

<p align="center">
  <a href="docs/assets/widgets.webp"><img src="docs/assets/widgets.webp" width="100%" alt="Three widget sizes showing room temperature, Eco target, a heater countdown and a 24-hour temperature chart"></a>
</p>

## Privacy and support

Your temperature history stays on your Mac. You can clear it for each device. If you want to stay signed in, DrePilot can use your Mac’s Keychain. It doesn’t save your password to disk. [How sign-in works](Documentation/Guide.md#reconnecting-and-renewing-your-session)

If something isn’t working, check the [troubleshooting guide](Documentation/Guide.md#troubleshooting-and-privacy) or [ask for help on GitHub](https://github.com/dleclere/DrePilot/issues). Include your device model and the versions of DrePilot and macOS you’re using. Leave out account details, serial numbers and device IDs.

---

DrePilot is a free, open-source project independent of Dreo.

[License](LICENSE) · [Credits](Documentation/Building.md#integration-credits) · [Verify your download](Documentation/Building.md#verify-a-download) · [Build from source](Documentation/Building.md)
