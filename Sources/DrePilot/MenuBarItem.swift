import SwiftUI
import Combine

/// Own the native button so macOS places the icon to the right of the reading.
@MainActor final class MenuBarItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let model: Controller
    private var changes: AnyCancellable?
    private var expiry: Timer?
    private let popover = NSPopover()
    private let openMain: () -> Void
    var button: NSStatusBarButton? { item.button }
    var panel: NSView? { popover.isShown ? popover.contentViewController?.view : nil }

    init(model: Controller, openMain: @escaping () -> Void) {
        self.model = model
        self.openMain = openMain
        super.init()
        button?.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        button?.target = self
        button?.action = #selector(togglePanel)
        popover.behavior = .transient
        changes = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.update()
        }
        update()
    }

    @objc private func togglePanel() {
        guard let button else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        let menu = HeaterMenu(model: model) { [weak self] in
            self?.popover.performClose(nil)
            self?.openMain()
        }
        let host = NSHostingController(rootView: menu)
        host.sizingOptions = [.preferredContentSize]
        // Leave the system appearance dynamic unless the app has an explicit override.
        popover.appearance = NSApp.appearance
        popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        popover.contentViewController = host
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        host.view.window?.makeKey()
    }

    private func update() {
        guard let button else { return }
        let now = Date()
        let active = model.menuHeating(at: now)
        let text = model.menuTemperature ?? ""
        let icon = active ? Self.orangeWaves : Self.waves
        if button.title != text { button.title = text }
        if button.image !== icon { button.image = icon }
        button.imagePosition = text.isEmpty ? .imageOnly : .imageRight
        button.toolTip = active ? "DrePilot · Heating" : "DrePilot"
        button.setAccessibilityLabel([button.toolTip, text.isEmpty ? nil : text].compactMap { $0 }.joined(separator: ", "))

        // Expire stale indicators even during a stalled network request.
        let dates = [text.isEmpty && !active ? nil : model.reported?.time,
                     active ? model.reportedHome?.time : nil]
        let deadline = dates.compactMap { $0 }.min()?.addingTimeInterval(45.01)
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

    private static func waveImage(heating: Bool) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)
        guard let symbol = NSImage(systemSymbolName: "heat.waves", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return nil }
        let image = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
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
