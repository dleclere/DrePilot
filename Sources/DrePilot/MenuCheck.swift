#if DEBUG
import SwiftUI
import ThermalCore

// Exercise the real menu bar panel in this debug process only. All clicks
// target its own window number and the controller uses an offline stub.
extension SampleRenderer {
    static func checkMenu(_ model: Controller, menu: MenuBarItem) async {
        func pause() async { try? await Task.sleep(nanoseconds: 400_000_000) }
        func button() -> NSStatusBarButton { menu.button! }
        func checkColour(_ name: String, heating: Bool) {
            let view = button()
            precondition(view.imagePosition == (view.title.isEmpty ? .imageOnly : .imageRight))
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Evidence/" + name + ".png"))
            var orange = 0, orangeText = 0
            let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
            let split = bitmap.pixelsWide - Int(28 * scale)
            var textBounds = CGRect.null, iconBounds = CGRect.null
            for x in 0..<bitmap.pixelsWide {
                for y in 0..<bitmap.pixelsHigh {
                    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
                    let pixel = CGRect(x: x, y: y, width: 1, height: 1)
                    if x >= split { iconBounds = iconBounds.union(pixel) }
                    else { textBounds = textBounds.union(pixel) }
                    guard c.redComponent > 0.85, c.greenComponent > 0.28, c.greenComponent < 0.72,
                          c.blueComponent < 0.4 else { continue }
                    if x >= split { orange += 1 }
                    else { orangeText += 1 }
                }
            }
            if !view.title.isEmpty {
                print(name, "text", textBounds, "icon", iconBounds)
                guard !textBounds.isNull, !iconBounds.isNull, iconBounds.minX > textBounds.maxX,
                      abs(textBounds.midY - iconBounds.midY) <= 1 else { exit(1) }
            }
            print(name, "orange pixels", orange, "orange text", orangeText, "title", view.title)
            guard heating ? orange >= 12 : orange == 0, orangeText == 0 else { exit(1) }
        }
        func visiblePanel() -> NSView? { menu.panel }
        func panel() -> NSView {
            guard let current = visiblePanel() else {
                print("Menu panel lost focus before the next action")
                exit(1)
            }
            return current
        }
        func setPanel(open: Bool) async {
            // Finishing a miniaturisation can dismiss a transient panel.
            for _ in 0..<3 {
                if (visiblePanel() != nil) != open { button().performClick(nil) }
                await pause()
                if (visiblePanel() != nil) == open { return }
            }
            print("Could not settle menu panel visibility")
            exit(1)
        }
        func capture(_ name: String) {
            let view = panel()
            view.layoutSubtreeIfNeeded()
            print(name, view.bounds.size)
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Evidence/" + name + ".png"))
        }
        func click(_ x: CGFloat, _ yFromTop: CGFloat) async {
            let view = panel()
            let w = view.window!
            let location = NSPoint(x: x, y: view.isFlipped ? yFromTop : view.bounds.height - yFromTop)
            let point = view.convert(location, to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSApp.postEvent(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                    context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!, atStart: false)
            }
            await pause()
        }
        func mainWindow() -> NSWindow? { NSApp.windows.first { $0.title == "DrePilot" && $0.isVisible } }
        func runCommand(_ title: String) async {
            let menu = menu.commandMenu()
            let commands = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
            precondition(commands == ["Advanced Controls", "Refresh", "Settings…", "Quit DrePilot"])
            let index = menu.indexOfItem(withTitle: title)
            precondition(index >= 0 && menu.items[index].isEnabled)
            menu.performActionForItem(at: index)
            await pause()
        }
        func openControls() async -> NSWindow {
            await setPanel(open: true)
            await runCommand("Advanced Controls")
            // AppKit restores miniaturised windows asynchronously.
            for _ in 0..<20 {
                if let window = mainWindow(), !window.isMiniaturized, window.isKeyWindow, menu.panel == nil {
                    precondition(NSApp.activationPolicy() == .accessory)
                    return window
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            print("Advanced Controls failed. Visible:", mainWindow() != nil, "key:", mainWindow()?.isKeyWindow == true,
                  "active:", NSApp.isActive, "panel open:", menu.panel != nil)
            exit(1)
        }
        await pause()
        precondition(NSApp.activationPolicy() == .accessory && mainWindow() == nil)
        precondition(button().window?.isVisible == true && button().image != nil)
        print("Cold launch with menu item, no main window and accessory activation passed")
        precondition(model.signedIn && model.reading?.device.id == "preview")
        print("Simulated saved session restored before opening the main window")
        model.showMenuTemperature = true
        await pause()
        checkColour("MenuNeutral", heating: false)
        model.simulateMenuHeat()
        await pause()
        checkColour("MenuHeating", heating: true)
        precondition(button().toolTip?.components(separatedBy: "\n").first == "Living room · Eco · Heating")
        precondition(button().accessibilityLabel()?.contains("DrePilot") == true)
        precondition(button().title == degrees(19.4))
        model.showMenuTemperature = false
        await pause()
        checkColour("MenuHeatingIcon", heating: true)
        model.disconnectHome()
        await pause()
        checkColour("MenuNeutralIcon", heating: false)
        await setPanel(open: true)
        capture("MenuHeaters")
        precondition(model.devices.count == 2)
        await model.choose(model.devices[1])
        await pause()
        precondition(model.selected?.name == "Study" && model.reading?.on == false)
        capture("MenuStudy")
        model.connectionInterrupted()
        await pause()
        precondition(model.currentReading(at: Date()) == nil)
        capture("MenuDisconnected")
        await model.connectionRestored()
        await pause()
        precondition(model.currentReading(at: Date())?.device.id == "preview-study")
        await setPanel(open: false)
        print("Multiple heaters and read-only recovery passed")
        model.leave()
        await pause()
        await setPanel(open: true)
        precondition(button().toolTip?.components(separatedBy: "\n").first == "DrePilot controls")
        capture("MenuSignedOut")
        precondition(button().toolTip?.contains("Right-click") == true)
        precondition(menu.commandMenu().item(withTitle: "Advanced Controls")?.keyEquivalent == "o")
        precondition(menu.commandMenu().item(withTitle: "Refresh")?.isEnabled == false)
        await setPanel(open: false)
        model.startPreview()
        await setPanel(open: true)
        precondition(button().toolTip?.components(separatedBy: "\n").first == "Offline preview")
        capture("Menu")
        let initial = model.reading!.nativeTarget!
        // Keep the picker in the same place while the controls below it change.
        let ecoHeight = panel().frame.height
        let top = panel().window!.frame.maxY
        precondition(panel().window is QuickPanel && panel().window?.styleMask.contains(.titled) == false)
        precondition(ecoHeight < 175 && panel().frame.width == HeaterMenu.width)
        await runCommand("Refresh")
        precondition(menu.panel != nil)
        for (x, mode) in [(98, "h1"), (154, "h2"), (210, "h3"), (266, "fan_only")] {
            await click(CGFloat(x), 89)
            precondition(panel().window!.frame.maxY == top)
            guard model.reading?.modeID == mode, model.reading?.on == true else {
                print("Expected", mode, "got", model.reading?.modeID ?? "none")
                capture("MenuMiss")
                exit(1)
            }
            if mode == "h2" {
                capture("MenuHeat")
                precondition(panel().frame.height < ecoHeight)
            }
        }
        capture("MenuFan")
        await click(254, 123)
        precondition(model.home?.fan == 3)
        await click(42, 89)
        precondition(model.reading?.eco == true && panel().frame.height == ecoHeight)
        print("H1, H2, H3, Fan only, F3 and Eco passed without opening the main window")
        precondition(mainWindow() == nil)
        model.request(.toggle("childlock_switch", true), for: "preview")
        await pause()
        await click(266, 89)
        precondition(model.reading?.locked == true && model.reading?.eco == true)
        model.request(.toggle("childlock_switch", false), for: "preview")
        await pause()
        print("Child lock prevented the mode change")
        await click(279, ecoHeight - 24)
        precondition(model.reading?.nativeTarget == initial + 1)
        await click(265, 21)
        precondition(model.reading?.on == false)
        let standbyHeight = panel().frame.height
        capture("MenuStandby")
        await click(265, 21)
        precondition(panel().frame.height > standbyHeight && model.reading?.on == false)
        capture("MenuConfirm")
        await setPanel(open: false)
        await setPanel(open: true)
        precondition(panel().frame.height == standbyHeight && model.reading?.on == false)
        print("Eco adjustment, off and dismissal of power confirmation passed")
        let fan = model.devices.first(where: \.isFan)!
        await model.choose(fan)
        await pause()
        capture("MenuTowerFan")
        checkColour("MenuFanIcon", heating: false)
        precondition(model.home == nil && model.reading?.fanSpeed == 5 && button().image != nil)
        await click(279, 117)
        precondition(model.reading?.fanSpeed == 6)
        await click(135, 163)
        precondition(model.reading?.extras.first { $0.id == "oscillate" }?.value == false)
        model.request(.mode("sleep"), for: fan.id)
        await pause()
        precondition(model.reading?.fanSpeed == 6 && model.reading?.modeName == "Sleep")
        precondition(panel().frame.width == HeaterMenu.width && mainWindow() == nil)
        print("Standalone fan, speed, mode and heater isolation passed")
        await setPanel(open: false)
        model.leave()
        await model.login(email: "", password: "", remember: false)
        model.showMenuTemperature = true
        await pause()
        precondition(button().title == degrees(19.4) && button().image != nil)
        print("Icon with optional temperature passed")
        precondition(mainWindow() == nil)
        await setPanel(open: true)
        await runCommand("Settings…")
        guard let settings = NSApp.windows.first(where: { $0.title == "DrePilot Settings" && $0.isKeyWindow }),
              mainWindow() == nil, menu.panel == nil, !settings.styleMask.contains(.miniaturizable),
              !settings.styleMask.contains(.resizable) else {
            print("Failed to open independent Settings window")
            exit(1)
        }
        settings.performClose(nil)
        await pause()
        precondition(!settings.isVisible)
        print("Opening Settings from the menu without a main window passed")
        let window = await openControls()
        print("Advanced Controls creates a key window without a Dock icon")
        window.miniaturize(nil)
        await pause()
        precondition(window.isMiniaturized)
        let restored = await openControls()
        precondition(restored === window)
        print("Reopening a minimised window passed")
        mainWindow()!.performClose(nil)
        await pause()
        precondition(mainWindow() == nil && button().window?.isVisible == true)
        await setPanel(open: true)
        let shortcut = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel().window!.windowNumber,
            context: nil, characters: "o", charactersIgnoringModifiers: "o", isARepeat: false, keyCode: 31)!
        precondition(panel().window!.performKeyEquivalent(with: shortcut))
        await pause()
        precondition(mainWindow() === window && menu.panel == nil)
        print("Reopening a closed window with Command-O passed")
    }
}
#endif
