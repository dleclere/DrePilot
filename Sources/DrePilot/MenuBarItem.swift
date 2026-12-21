import SwiftUI
import Combine

/// Own the native button so macOS places the icon to the right of the reading.
@MainActor final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model: Controller
    private var changes: AnyCancellable?
    private var appearanceChanges: AnyCancellable?
    private var expiry: Timer?
    private var quickPanel: QuickPanel?
    private var showShortcutHint = true
    private let openMain: () -> Void
    private let openPreferences: () -> Void
    var button: NSStatusBarButton? { item.button }
    var panel: NSView? { quickPanel?.controls }

    init(model: Controller, openMain: @escaping () -> Void, openPreferences: @escaping () -> Void) {
        self.model = model
        self.openMain = openMain
        self.openPreferences = openPreferences
        super.init()
        button?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        button?.target = self
        button?.action = #selector(handleClick)
        button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button?.setAccessibilityHelp("Click for quick controls. Control-click for Advanced Controls and Settings.")
        button?.setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: "Show commands") { [weak self] in
                self?.showCommands()
                return true
            }
        ])
        changes = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.update()
        }
        appearanceChanges = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.update() }
        update()
    }

    @objc private func handleClick() {
        let event = NSApp.currentEvent
        if Self.showsCommands(type: event?.type, modifiers: event?.modifierFlags ?? []) {
            showCommands()
            return
        }
        guard let button else { return }
        if quickPanel != nil { closePanel(); return }
        let content = HeaterMenu(model: model, signIn: { [weak self] in self?.advancedControls() },
                                 close: { [weak self] in self?.closePanel() },
                                 resize: { [weak self] size in self?.quickPanel?.position(size: size) })
        let panel = QuickPanel(anchor: button, content: content)
        panel.dismiss = { [weak self] in self?.closePanel() }
        panel.shortcut = { [weak self] event in
            guard let self, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command else { return false }
            return self.commandMenu().performKeyEquivalent(with: event)
        }
        quickPanel = panel
        button.highlight(true)
        panel.present()
    }

    static func showsCommands(type: NSEvent.EventType?, modifiers: NSEvent.ModifierFlags) -> Bool {
        type == .rightMouseUp || (type == .leftMouseUp && modifiers.contains(.control))
    }

    private func closePanel() {
        guard let panel = quickPanel else { return }
        quickPanel = nil
        panel.hide()
        button?.highlight(false)
    }

    private func showCommands() {
        guard let button else { return }
        closePanel()
        showShortcutHint = false
        update()
        button.highlight(true)
        defer { button.highlight(false) }
        let y = button.isFlipped ? button.bounds.maxY + 10 : button.bounds.minY - 10
        commandMenu().popUp(positioning: nil, at: NSPoint(x: button.bounds.minX, y: y), in: button)
    }

    func commandMenu() -> NSMenu {
        let menu = NSMenu()
        menu.appearance = NSApp.appearance
        menu.autoenablesItems = false
        @discardableResult
        func add(_ title: String, _ symbol: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
            let command = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            command.target = self
            command.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            return command
        }
        add("Advanced Controls", "macwindow", #selector(advancedControls), "o")
        add("Refresh", "arrow.clockwise", #selector(refresh), "r").isEnabled = canRefresh
        menu.addItem(.separator())
        add("Settings…", "gearshape", #selector(settings), ",")
        menu.addItem(.separator())
        add("Quit DrePilot", "power", #selector(quit), "q")
        return menu
    }

    private var canRefresh: Bool { model.signedIn && !model.inUse && !model.restoring }

    @objc private func advancedControls() { closePanel(); openMain() }
    @objc private func settings() { closePanel(); openPreferences() }
    @objc private func quit() { closePanel(); NSApp.terminate(nil) }

    @objc private func refresh() {
        guard canRefresh else { return }
        Task {
            if model.selected == nil { await model.discover() }
            else { await model.refresh() }
        }
    }

    private func update() {
        guard let button else { return }
        let now = Date()
        let active = model.menuHeating(at: now)
        let text = model.menuTemperature ?? ""
        let differentiate = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
        let icon: NSImage?
        if model.selected?.isFan == true {
            icon = model.currentReading(at: now)?.on == true ? Self.fanOn : Self.fan
        } else {
            icon = active ? (differentiate ? Self.flame : Self.orangeWaves) : Self.waves
        }
        if button.title != text { button.title = text }
        if button.image !== icon { button.image = icon }
        button.imagePosition = text.isEmpty ? .imageOnly : .imageRight
        quickPanel?.position()
        let status = model.menuTooltip(at: now)
        let tooltip = showShortcutHint ? status + "\nRight-click for Advanced Controls and Settings." : status
        if button.toolTip != tooltip { button.toolTip = tooltip }
        button.setAccessibilityLabel(["DrePilot", status, text.isEmpty ? nil : text].compactMap { $0 }.joined(separator: ", "))

        // Expire stale indicators even during a stalled network request.
        let dates = [model.reported?.time, model.reportedHome?.time]
        let deadline = dates.compactMap { $0?.addingTimeInterval(45.01) }.filter { $0 > now }.min()
        guard deadline != expiry?.fireDate else { return }
        expiry?.invalidate()
        expiry = nil
        if let deadline {
            let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
                // The panel, diagnostics and widget must also stop displaying
                // live values if a network read stalls past the deadline.
                Task { @MainActor in self?.model.objectWillChange.send() }
            }
            RunLoop.main.add(timer, forMode: .common)
            expiry = timer
        }
    }

    // Use identical bounds in both states to avoid a shift when the colour changes.
    private static let waves = waveImage(heating: false)
    private static let orangeWaves = waveImage(heating: true)

    private static let flame = waveImage(heating: true, alternate: true)

    private static let fan = fanImage(active: false)
    private static let fanOn = fanImage(active: true)

    private static func fanImage(active: Bool) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        guard let outline = NSImage(systemSymbolName: "fan", accessibilityDescription: "DrePilot fan")?
            .withSymbolConfiguration(config) else { return nil }
        guard active, let filled = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: "DrePilot fan on")?
            .withSymbolConfiguration(config) else { return outline }
        let image = NSImage(size: outline.size, flipped: false) { rect in
            filled.draw(in: rect)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "DrePilot fan on"
        return image
    }

    private static func waveImage(heating: Bool, alternate: Bool = false) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        guard let symbol = NSImage(systemSymbolName: "heat.waves", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        let flame = NSImage(systemSymbolName: "flame.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        let image = NSImage(size: symbol.size, flipped: false) { rect in
            if alternate, let flame {
                let width = min(rect.width, rect.height * flame.size.width / flame.size.height)
                flame.draw(in: CGRect(x: rect.midX - width / 2, y: 0, width: width, height: rect.height))
            } else {
                symbol.draw(in: rect)
            }
            let orange = NSColor(srgbRed: 1, green: 0.50, blue: 0.04, alpha: 1)
            (heating ? orange : NSColor.black).setFill()
            rect.fill(using: .sourceIn)
            return true
        }
        image.isTemplate = !heating
        image.accessibilityDescription = heating ? "DrePilot heating" : "DrePilot"
        return image
    }
}
