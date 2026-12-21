import AppKit
import Combine
import SwiftUI

/// The accessory app owns its window rather than opening a WindowGroup at login.
/// Use an AppKit toolbar so navigation shares the title bar and can collapse to
/// a menu automatically when the window becomes narrow.
@MainActor
final class ControlsWindow: NSWindow, NSToolbarDelegate {
    private static let pagesID = NSToolbarItem.Identifier("DrePilot.pages")
    private static let refreshID = NSToolbarItem.Identifier("DrePilot.refresh")
    private static let settingsID = NSToolbarItem.Identifier("DrePilot.settings")
    private let model: Controller
    private let openPreferences: () -> Void
    private var changes: AnyCancellable?
    private var resize: AnyCancellable?
    private lazy var pages = NSToolbarItemGroup(
        itemIdentifier: Self.pagesID, titles: Page.allCases.map(\.rawValue), selectionMode: .selectOne,
        labels: nil, target: self, action: #selector(selectPage))
    private lazy var refreshItem = NSToolbarItem(itemIdentifier: Self.refreshID)
    private lazy var settingsItem = NSToolbarItem(itemIdentifier: Self.settingsID)

    init(model: Controller, restoreFrame: Bool = true, openPreferences: @escaping () -> Void) {
        self.model = model
        self.openPreferences = openPreferences
        super.init(contentRect: NSRect(origin: .zero, size: DrePilotLayout.initial),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        // Keep the unified toolbar on one line. A window subtitle reserves
        // a second row even when AppKit doesn't draw the subtitle.
        title = "DrePilot"
        toolbarStyle = .unified
        isReleasedWhenClosed = false
        isRestorable = false
        let host = NSHostingController(rootView: MainView(model: model))
        host.sizingOptions = []
        contentViewController = host
        contentMinSize = DrePilotLayout.minimum
        updateToolbar()
        setContentSize(DrePilotLayout.initial)
        center()
        if restoreFrame { setFrameAutosaveName("HearthControls") }
        resize = NotificationCenter.default.publisher(for: NSWindow.didResizeNotification, object: self)
            .sink { [weak self] _ in self?.adaptNavigation() }
        adaptNavigation()
        changes = model.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.updateToolbar()
        }
    }

    private func adaptNavigation() {
        let compact = frame.width < 760
        let visibility: NSWindow.TitleVisibility = toolbar != nil && frame.width < 520 ? .hidden : .visible
        if titleVisibility != visibility { titleVisibility = visibility }
        guard toolbar != nil else { return }
        let representation: NSToolbarItemGroup.ControlRepresentation = compact ? .collapsed : .expanded
        if pages.controlRepresentation != representation { pages.controlRepresentation = representation }
        let label = compact ? title(for: model.page) : "View"
        if pages.label != label { pages.label = label }
    }

    private func title(for page: Page) -> String {
        page == .comfort && model.selected?.isFan == true ? "Timer" : page.rawValue
    }

    private func updateToolbar() {
        guard model.signedIn else {
            if toolbar != nil { toolbar = nil; adaptNavigation() }
            return
        }
        if toolbar == nil {
            let bar = NSToolbar(identifier: "DrePilot")
            bar.delegate = self
            bar.displayMode = .iconOnly
            bar.centeredItemIdentifiers = [Self.pagesID]
            toolbar = bar
        }
        let selected = Page.allCases.firstIndex(of: model.page) ?? 0
        for (index, item) in pages.subitems.enumerated() {
            let name = title(for: Page.allCases[index])
            if item.label != name {
                item.label = name
                item.toolTip = "\(name) (⌘\(index + 1))"
            }
        }
        if pages.selectedIndex != selected { pages.selectedIndex = selected }
        adaptNavigation()
        pages.isEnabled = model.reading != nil
        refreshItem.isEnabled = !model.inUse && model.selected != nil
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.pagesID, .flexibleSpace, Self.refreshID, Self.settingsID]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        switch id {
        case Self.pagesID:
            pages.label = "View"
            pages.controlRepresentation = .automatic
            pages.autovalidates = false
            pages.visibilityPriority = .high
            for (index, item) in pages.subitems.enumerated() {
                item.toolTip = "\(Page.allCases[index].rawValue) (⌘\(index + 1))"
            }
            return pages
        case Self.refreshID:
            refreshItem.label = "Refresh"
            refreshItem.toolTip = "Refresh device (⌘R)"
            refreshItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh device")
            refreshItem.target = self
            refreshItem.action = #selector(refresh)
            refreshItem.autovalidates = false
            refreshItem.visibilityPriority = .low
            return refreshItem
        case Self.settingsID:
            settingsItem.label = "Settings…"
            settingsItem.toolTip = "Settings (⌘,)"
            settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "Settings")
            settingsItem.target = self
            settingsItem.action = #selector(settings)
            return settingsItem
        default: return nil
        }
    }

    @objc private func settings() { openPreferences() }

    @objc private func refresh() {
        guard model.selected != nil, !model.inUse else { return }
        Task { await model.refresh() }
    }

    @objc private func selectPage() {
        guard model.reading != nil, Page.allCases.indices.contains(pages.selectedIndex) else { return }
        model.page = Page.allCases[pages.selectedIndex]
    }

    // Accessory apps don't have their own application menu. Keep shortcuts
    // local to this window and leave all text editing and sheet keys to AppKit.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if attachedSheet == nil, event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let key = event.charactersIgnoringModifiers {
            if key == "," { openPreferences(); return true }
            if key == "q" { NSApp.terminate(nil); return true }
            if key == "w" { performClose(nil); return true }
            if key == "r", model.signedIn { refresh(); return true }
            if let number = Int(key), let page = Page.numbered(number), model.reading != nil {
                model.page = page
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }
}

extension Page {
    static func numbered(_ number: Int) -> Page? {
        guard (1...allCases.count).contains(number) else { return nil }
        return allCases[number - 1]
    }
}
