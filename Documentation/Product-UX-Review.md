# DrePilot product and user experience review

15 December 2026 · Reviewed 1.8.3 · Changes in 1.8.4, build 20

Two independent reviewers assessed the app from a product owner’s and a macOS UX designer’s perspective. Both recommended keeping the compact quick panel. Both found that a household with two heaters had to leave the panel to switch rooms.

## Product owner review

The priority was whether people can tell which heater they’re controlling, whether the reading is current and what happens after they close the app.

| Priority | Finding | Change and acceptance check |
| --- | --- | --- |
| High | A Mac timer could remain visible in the widget after the user confirmed quitting. | On confirmed quit, clear the Mac timer before saving the widget snapshot. A confirmed heater timer survives. Tests cover both cases and check that quitting sends no command. |
| High | An old target or switch could look current after the measurement expired. | After 45 seconds without a fresh reading, hide the quick controls, mark last readings in the window and remove live diagnostic values. The existing command checks already enforced freshness. Test expiry, network loss and recovery separately. |
| High | The source and confirmation state of a countdown were easy to miss. | Name the timer source on the timer page, in quick controls and on medium and large widgets. Show pending changes in the app. Only confirmed heater times reach the widget. Explain how to refresh when the extra session has no current reading. |
| Medium | Switching heaters required finding a menu in the full window’s footer. | Offer a name picker only when there are multiple heaters. Distinguish duplicate names by a short identifier suffix in the app. A Mac timer blocks switching. Tests check that an action for the previous heater cannot affect the new selection. |
| Medium | First-run directions relied on finding the right-click menu. | Start with a normal click and **Sign In**. Offer the offline preview on that screen. Explain right-click on hover until the shortcut menu has been opened in this session. **⌘O** in the quick panel opens Advanced Controls. |

## UX designer review

The priority was whether quick adjustments are easy to reach and whether the same state has the same meaning across surfaces.

| Area | Decision |
| --- | --- |
| Power and heat | A neutral status dot represents ordinary power states. Only a fresh, confirmed heating report gets an orange flame and the word **Heating**. The optional dial glow remains a separate display preference. |
| Fan speed | Use the same native segmented control in the quick panel and full window. The accessibility tree now exposes which of F1, F2 and F3 is selected. Main-window heat buttons have spoken names such as **Heat level 2**. |
| Temperature | Increase each quick adjustment target from 28 × 26 to 36 × 30 points. Keep the panel width at 308 points and leave the area around the controls free of additional borders. |
| Sign-in | Replace the hard-coded model name with menu bar instructions. Return keyboard focus to Email after preview, or Password when the address is already known. |
| Contrast and Settings | An offscreen image suggested a low-contrast power button. The composited light and dark windows showed readable labels. Retain the native glass button. The preview Settings window exposes a scroll area and its controls fit at the tested text size. |

## Verification and limits

The reviewers inspected source, documentation and existing screenshots. The follow-up used an offline native app, simulated device responses and macOS accessibility inspection. It covered the quick panel, keyboard shortcuts, sign-in, fan selection, settings, child lock, power confirmation and recovery. Window tests exercised widths from 360 to 1120 points. Render checks covered five sizes in each appearance, including 360 × 380 and 1220 × 790.

A complete VoiceOver walkthrough, enlarged system text, physical multi-heater switching and real countdown expiry remain untested. WidgetKit controls when a changed snapshot appears onscreen. For a follow-up usability study, ask a first-time user to find the preview, switch rooms, identify which timer will survive quitting and explain the difference between **On** and **Heating** without consulting the guide.
