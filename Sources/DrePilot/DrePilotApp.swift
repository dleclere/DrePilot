import SwiftUI
import ThermalCore

#if DEBUG
private let isVisualTest = CommandLine.arguments.contains { ["--check-menu", "--check-window", "--render-samples", "--preview-window"].contains($0) }
#endif

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    // The session, polling and timers belong to the app, even when the
    // full controls have never been opened.
    let model: Controller = {
        #if DEBUG
        if isVisualTest {
            let stub = UnconfirmedPreview()
            return Controller(service: stub, storage: stub, wait: { _ in })
        }
        #endif
        return Controller(production: true)
    }()
    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var connection: ConnectionMonitor?
    private var widgets: WidgetBridge?
    private var pendingRoute: WidgetRoute?
    private var launchComplete = false
    private lazy var menu = MenuBarItem(model: model,
        openMain: { [weak self] in self?.showMain() }, openPreferences: { [weak self] in self?.showSettings() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if isVisualTest {
            if CommandLine.arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
            if CommandLine.arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        }
        #endif
        _ = menu
        #if DEBUG
        // A bare SwiftPM executable launches without the bundle's LSUIElement.
        NSApp.setActivationPolicy(.accessory)
        if CommandLine.arguments.contains("--check-menu") {
            Task {
                await model.restore()
                await SampleRenderer.checkMenu(model, menu: menu)
                NSApp.terminate(nil)
            }
            return
        }
        if CommandLine.arguments.contains("--preview-window") {
            model.startPreview()
            showMain()
            return
        }
        if CommandLine.arguments.contains("--check-window") {
            showMain()
            Task {
                await SampleRenderer.checkWindow(model)
                NSApp.terminate(nil)
            }
            return
        }
        if CommandLine.arguments.contains("--render-samples") {
            Task {
                await SampleRenderer.run()
                NSApp.terminate(nil)
            }
            return
        }
        #else
        if CommandLine.arguments.contains("--enable-login-item") {
            LoginItem.enableForInstallation()
        }
        #endif
        connection = ConnectionMonitor(model)
        widgets = WidgetBridge(model: model)
        Task {
            await model.restore()
            widgets?.publish(model)
            launchComplete = true
            if let route = pendingRoute {
                pendingRoute = nil
                navigate(to: route)
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, let route = WidgetRoute(rawValue: url.absoluteString) else { return }
        if launchComplete { navigate(to: route) }
        else {
            pendingRoute = route
            showMain()
        }
    }

    private func navigate(to route: WidgetRoute) {
        model.page = route == .history && model.reading != nil ? .history : .controls
        showMain()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await model.tick() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Opening DrePilot again in Finder or Spotlight is an explicit request.
    // A normal launch at login still creates only the menu bar item.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if launchComplete { showMain() }
        return false
    }

    func showMain() {
        let window: NSWindow
        if let mainWindow {
            window = mainWindow
        } else {
            #if DEBUG
            let restoreFrame = !isVisualTest
            #else
            let restoreFrame = true
            #endif
            window = ControlsWindow(model: model, restoreFrame: restoreFrame) { [weak self] in self?.showSettings() }
            mainWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func showSettings() {
        if settingsWindow == nil {
            let view = MacSettings(model: model) { [weak self] in self?.settingsWindow?.close() }
            let host = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: host)
            window.title = "DrePilot Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if (model.pendingTimer || model.syncing) && !model.demo {
            let alert = NSAlert()
            alert.messageText = model.pendingTimer ? "Quit with a Mac timer running?" : "Quit before Dreo confirms your changes?"
            alert.informativeText = model.pendingTimer
                ? "If you quit, DrePilot cannot finish the off request. Check the device before leaving."
                : "Unsent changes will be discarded. Requests already sent may still take effect."
            alert.addButton(withTitle: "Keep DrePilot open")
            alert.addButton(withTitle: "Quit")
            if alert.runModal() != .alertSecondButtonReturn { return .terminateCancel }
        }
        model.prepareForTermination()
        widgets?.publish(model)
        return .terminateNow
    }
}

@main
struct DrePilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // Only the status item launches automatically. The controls are created on demand.
    var body: some Scene {
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { delegate.showSettings() }.keyboardShortcut(",")
                }
            }
    }
}

struct MainView: View {
    @ObservedObject var model: Controller
    var body: some View {
        GeometryReader { proxy in
            let layout = DrePilotLayout(window: proxy.size)
            Group {
                if model.signedIn { Dashboard(model: model) } else { SignIn(model: model) }
            }
            .environment(\.drePilotLayout, layout)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: DrePilotLayout.minimum.width, idealWidth: DrePilotLayout.initial.width, maxWidth: .infinity,
               minHeight: DrePilotLayout.minimum.height, idealHeight: DrePilotLayout.initial.height, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

#if DEBUG
// A deliberately unresponsive synthetic heater for visual checks of pending
// state and rollback. This code never opens a socket or accesses Keychain.
private struct UnconfirmedPreview: HeaterService, SessionStore {
    let heater = PreviewHeater(nativeFahrenheit: true)
    func login(email: String, password: String, route: LoginRoute) async throws -> Session { try Session("preview:EU") }
    func heaters(_ session: Session) async throws -> [Heater] {
        guard CommandLine.arguments.contains("--check-menu") else { return [heater.device] }
        return [heater.device, Heater(["deviceSn": "preview-study", "deviceName": "Study", "model": "DR-HSH006S"])!]
    }
    func read(_ device: Heater, _ session: Session) async throws -> Reading {
        if device.id == heater.device.id { return try heater.read() }
        return try Reading(["connected": true, "power_switch": false, "temperature": 17], device: device)
    }
    func write(_ change: Change, to device: Heater, session: Session) async throws {
        try await Task.sleep(nanoseconds: 900_000_000)
    }
    func read() throws -> Session? { try Session("preview:EU") }
    func save(_ session: Session) throws {}
    func clear() throws {}
}

@MainActor enum SampleRenderer {
    static func checkWindow(_ model: Controller) async {
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard let window = NSApp.windows.first(where: { $0.title == "DrePilot" && $0.isVisible }) else {
            print("No visible main window")
            return
        }
        let original = window.frame
        model.startPreview()
        try? await Task.sleep(nanoseconds: 300_000_000)
        precondition(window.toolbar != nil)
        let titleHeight = window.frame.height - window.contentLayoutRect.height
        print("Window resizable", window.styleMask.contains(.resizable), "title height", titleHeight)
        precondition(window.styleMask.contains(.resizable))
        for (width, height) in [(360, 380), (400, 710), (519, 540), (520, 540), (620, 540), (720, 510),
                                (759, 530), (760, 530), (860, 610), (1120, 680), (360, 380)] {
            var frame = window.frame
            frame.size = NSSize(width: CGFloat(width), height: CGFloat(height) + titleHeight)
            window.setFrame(frame, display: true)
            try? await Task.sleep(nanoseconds: 160_000_000)
            let actual = window.contentLayoutRect.size
            print("Requested", width, height, "received", actual, "page", model.page.rawValue)
            precondition(actual == CGSize(width: width, height: height))
            precondition(window.title == "DrePilot" && window.subtitle.isEmpty)
            precondition(window.titleVisibility == (width < 520 ? .hidden : .visible))
            guard let pages = window.toolbar?.visibleItems?.compactMap({ $0 as? NSToolbarItemGroup }).first else {
                preconditionFailure("Page selector disappeared into toolbar overflow at width \(width)")
            }
            precondition(pages.selectedIndex == Page.allCases.firstIndex(of: model.page))
            if width == 400 { model.page = .comfort }
            if width == 720 { model.page = .history }
            if width == 1120 { model.page = .controls }
        }
        model.leave()
        try? await Task.sleep(nanoseconds: 180_000_000)
        precondition(window.toolbar == nil && window.titleVisibility == .visible)
        window.setFrame(original, display: true)
    }

    static func run() async {
        // Render simulated devices only. No Keychain access.
        let model = Controller()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 510),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        let hosting = NSHostingView(rootView: MainView(model: model))
        window.contentView = hosting
        window.orderBack(nil)
        func render(_ name: String) async {
            try? await Task.sleep(nanoseconds: 210_000_000)
            hosting.layoutSubtreeIfNeeded()
            guard let bitmap = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
            hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "Evidence/" + name + ".png"))
        }
        if CommandLine.arguments.contains("--sizes") {
            let directory = URL(fileURLWithPath: "Evidence/WindowSizes", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let sizes: [(String, Int, Int)] = [
                ("Small", 360, 380), ("Compact", 400, 710), ("Medium", 620, 540),
                ("Short", 820, 400), ("Wide", 1220, 790)
            ]
            for (name, width, height) in sizes {
                let session = Controller()
                hosting.rootView = MainView(model: session)
                let size = NSSize(width: width, height: height)
                window.setContentSize(size)
                await render("WindowSizes/\(name)-SignIn")
                precondition(hosting.bounds.size == size, "Window must accept \(size), got \(hosting.bounds.size)")
                session.startPreview()
                if CommandLine.arguments.contains("--fan"), let fan = session.devices.first(where: \.isFan) {
                    await session.choose(fan)
                }
                for page in Page.allCases {
                    session.page = page
                    await render("WindowSizes/\(name)-\(page)")
                    precondition(hosting.bounds.size == size)
                }
                session.leave()
            }
            window.orderOut(nil)
            return
        }
        await render("SignIn")
        model.startPreview()
        window.setContentSize(NSSize(width: 860, height: 610))
        await render("Preview")
        model.page = .history
        await render("History")
        model.page = .comfort
        await render("Comfort")
        model.page = .device
        await render("Device")
        model.page = .controls
        await model.send(.mode("fan_only"), for: "preview")
        await render("Fan")
        await model.send(.mode("h2"), for: "preview")
        await render("Heat")
        await model.send(.power(false), for: "preview")
        await render("Off")
        await model.send(.toggle("childlock_switch", true), for: "preview")
        await render("Locked")
        if let fan = model.devices.first(where: \.isFan) {
            await model.choose(fan)
            await render("TowerFan")
            await model.send(.power(false), for: fan.id)
            await render("TowerFanOff")
        }
        let source = UnconfirmedPreview()
        let delayed = Controller(service: source, storage: source, wait: { _ in })
        await delayed.login(email: "", password: "", remember: false)
        hosting.rootView = MainView(model: delayed)
        for _ in 1...4 { delayed.adjust(by: 1, for: "preview") }
        await render("Syncing")
        await delayed.finishSync()
        await render("Rollback")
        window.orderOut(nil)
    }
}
#endif
