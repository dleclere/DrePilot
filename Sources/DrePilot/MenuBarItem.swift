import SwiftUI
import Combine

/// Own the native button so macOS places the icon to the right of the reading.
@MainActor final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model: Controller
    private var changes: AnyCancellable?
    private var appearanceChanges: AnyCancellable?
    private var expiry: Timer?
    private let popover = NSPopover()
    private let openMain: () -> Void
    private let openPreferences: () -> Void
    var button: NSStatusBarButton? { item.button }
    var panel: NSView? { popover.isShown ? popover.contentViewController?.view : nil }

    init(model: Controller, openMain: @escaping () -> Void, openPreferences: @escaping () -> Void) {
        self.model = model
        self.openMain = openMain
        self.openPreferences = openPreferences
        super.init()
        button?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        button?.target = self
        button?.action = #selector(togglePanel)
        popover.behavior = .transient
        changes = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.update()
        }
        appearanceChanges = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] _ in self?.update() }
        update()
    }

    @objc private func togglePanel() {
        guard let button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let menu = HeaterMenu(model: model, openMain: { [weak self] in
            guard let self else { return }
            presentWindow(openMain)
        }, openPreferences: { [weak self] in
            guard let self else { return }
            presentWindow(openPreferences)
        })
        let host = NSHostingController(rootView: menu)
        host.sizingOptions = [.preferredContentSize]
        // Leave the system appearance dynamic unless the app has an explicit override.
        popover.appearance = NSApp.appearance
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.contentViewController = host
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        host.view.window?.makeKey()
    }

    // Finish dismissing the transient panel before transferring key status.
    private func presentWindow(_ action: () -> Void) {
        popover.animates = false
        popover.performClose(nil)
        action()
    }

    private func update() {
        guard let button else { return }
        let now = Date()
        let active = model.menuHeating(at: now)
        let text = model.menuTemperature ?? ""
        let differentiate = NSWorkspace.shared.accessibilityDisplayShouldDifferentiateWithoutColor
        let icon = active ? (differentiate ? Self.flame : Self.orangeWaves) : Self.waves
        if button.title != text { button.title = text }
        if button.image !== icon { button.image = icon }
        button.imagePosition = text.isEmpty ? .imageOnly : .imageRight
        let tooltip = model.menuTooltip(at: now)
        if button.toolTip != tooltip { button.toolTip = tooltip }
        button.setAccessibilityLabel(["DrePilot", tooltip, text.isEmpty ? nil : text].compactMap { $0 }.joined(separator: ", "))

        // Expire stale indicators even during a stalled network request.
        let dates = [model.demo ? nil : model.reported?.time, active ? model.reportedHome?.time : nil]
        let deadline = dates.compactMap { $0?.addingTimeInterval(45.01) }.filter { $0 > now }.min()
        guard deadline != expiry?.fireDate else { return }
        expiry?.invalidate()
        expiry = nil
        if let deadline {
            let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.update() }
            }
            RunLoop.main.add(timer, forMode: .common)
            expiry = timer
        }
    }

    // Use identical bounds in both states to avoid a shift when the colour changes.
    private static let waves = waveImage(heating: false)
    private static let orangeWaves = waveImage(heating: true)

    private static let flame = waveImage(heating: true, alternate: true)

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
