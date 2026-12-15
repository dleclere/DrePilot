# DrePilot · macOS interface review

Reviewed 15 December 2026 against Apple’s [Human Interface Guidelines for macOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos). The most frequent task is checking one heater from the menu bar. The full window is for changing settings, reading history and managing timers.

## Findings and changes

| Area | What made the task harder | Current behaviour |
| --- | --- | --- |
| [Menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar) and [tooltips](https://developer.apple.com/design/human-interface-guidelines/offering-help) | Repeating the app name took space away from the heater and its state. | The tooltip reads “Living room · Eco · Heating” when recent reports confirm heating. Signed-out and preview states have separate text. The panel leads with the heater name. VoiceOver can still identify DrePilot. |
| [Settings](https://developer.apple.com/design/human-interface-guidelines/settings) and [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) | Login and display choices were on a heater timer page. Sign Out occupied a frequently used toolbar position. | The toolbar gear and the status item’s shortcut menu open Settings. The **⌘,** shortcut opens the same window. Login, temperature display and dial glow take effect immediately. Account details and Sign Out are grouped together. The preview has its own exit button. |
| [Colour](https://developer.apple.com/design/human-interface-guidelines/color) | Heating activity and chart series were difficult to tell apart without colour. | The panel names the heating state. When Differentiate Without Color is on, active heating also changes the waves to a flame. Room, target and optional sensor readings use solid, dashed and dotted lines with matching keys. |
| [Keyboard access](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos) | Inspecting readings depended on a pointer. Some time labels were clipped near the edge of the chart. | The focused chart supports **←** and **→**. A focus outline shows when it accepts keys. Narrow windows use shorter labels, and edge labels align inward. The legend exposes each series and value separately to accessibility clients. |
| [Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers) and [alerts](https://developer.apple.com/design/human-interface-guidelines/alerts) | Focus could be lost during a transition to the main window. A power confirmation needed a clear way to back out. | The panel closes before opening a window. The inline confirmation names the heater, moves accessibility focus to the question and supports Escape. Turning on requires an explicit choice. Closing the panel discards the pending choice. |

## Behaviour retained

The app starts in the menu bar without opening a window or appearing in the Dock. The optional temperature stays left of the icon. A stale or unconfirmed reading cannot light the heating indicator. The main window retains its native toolbar, adaptive page picker, system appearance and [Liquid Glass](https://developer.apple.com/design/human-interface-guidelines/materials) controls on macOS 26.

## Menu bar in 1.8.3

The quick panel follows the layout of Wi-Fi and Bluetooth on the Mac used for this review. The heater name and power switch share the top row. One translucent surface replaces the arrow and inset card. The panel stays anchored to the menu bar as mode-specific controls appear or disappear. Right-clicking or Control-clicking shows the native menu with **Advanced Controls**, **Refresh**, **Settings…** and **Quit DrePilot**. **Advanced Controls** opens the full window. When signed out, the panel also offers **Sign In**. The window toolbar retains its existing navigation and Settings controls.

## Verification and remaining checks

The offline heater and a simulated saved session exercised the menu, temperature alignment, confirmation dismissal, opening Settings, and restoring minimised and closed windows. The window test covered widths from 360 to 1120 points. Light and Dark render checks covered five sizes from 360 × 380 to 1220 × 790 points across sign-in and four app pages. Keyboard checks covered opening and closing Settings, switching to History and stepping through readings.

The review used macOS 26. It did not exercise physical heater commands, live login changes or a complete VoiceOver session. A follow-up on macOS 14 and 15, and hands-on checks with VoiceOver, Increase Contrast and Differentiate Without Color enabled, would extend coverage.
