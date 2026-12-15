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
    private static let accountID = NSToolbarItem.Identifier("DrePilot.account")
    private let model: Controller
    private var changes: AnyCancellable?
    private var resize: AnyCancellable?
    private lazy var pages = NSToolbarItemGroup(
        itemIdentifier: Self.pagesID, titles: Page.allCases.map(\.rawValue), selectionMode: .selectOne,
        labels: nil, target: self, action: #selector(selectPage))
    private lazy var refreshItem = NSToolbarItem(itemIdentifier: Self.refreshID)
    private lazy var leaveItem = NSToolbarItem(itemIdentifier: Self.accountID)

    init(model: Controller, restoreFrame: Bool = true) {
        self.model = model
        super.init(contentRect: NSRect(origin: .zero, size: DrePilotLayout.initial),
                   styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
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
        let label = compact ? model.page.rawValue : "View"
        if pages.label != label { pages.label = label }
    }

    private func updateToolbar() {
        guard model.signedIn else {
            if toolbar != nil { toolbar = nil; subtitle = ""; adaptNavigation() }
            return
        }
        if toolbar == nil {
            let bar = NSToolbar(identifier: "DrePilot")
            bar.delegate = self
            bar.displayMode = .iconOnly
            bar.centeredItemIdentifiers = [Self.pagesID]
            toolbar = bar
        }
        let context = model.demo ? "Preview" : (model.selected?.name ?? "")
        if subtitle != context { subtitle = context }
        let selected = Page.allCases.firstIndex(of: model.page) ?? 0
        if pages.selectedIndex != selected { pages.selectedIndex = selected }
        adaptNavigation()
        pages.isEnabled = model.reading != nil
        refreshItem.isEnabled = !model.inUse && model.selected != nil
        leaveItem.isEnabled = !model.busy && !model.syncing
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.pagesID, .flexibleSpace, Self.refreshID, Self.accountID]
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
            refreshItem.toolTip = "Refresh heater (⌘R)"
            refreshItem.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh heater")
            refreshItem.target = self
            refreshItem.action = #selector(refresh)
            refreshItem.autovalidates = false
            refreshItem.visibilityPriority = .low
            return refreshItem
        case Self.accountID:
            leaveItem.label = model.demo ? "Exit Preview" : "Sign Out…"
            leaveItem.toolTip = leaveItem.label
            leaveItem.image = NSImage(systemSymbolName: model.demo ? "xmark.circle" : "rectangle.portrait.and.arrow.right",
                                      accessibilityDescription: leaveItem.label)
            leaveItem.target = self
            leaveItem.action = #selector(leave)
            leaveItem.autovalidates = false
            return leaveItem
        default: return nil
        }
    }

    @objc private func leave() {
        guard !model.busy, !model.syncing else { return }
        let timer = model.localEnd != nil
        if model.demo && !timer { model.leave(); return }
        let alert = NSAlert()
        alert.messageText = timer ? "Cancel the Mac timer and sign out?" : "Sign out of DrePilot?"
        alert.informativeText = "The heater will keep its current settings."
        alert.addButton(withTitle: timer ? "Keep Timer" : "Cancel")
        alert.addButton(withTitle: timer ? "Cancel Timer and Sign Out" : "Sign Out").hasDestructiveAction = true
        alert.beginSheetModal(for: self) { [weak self] result in
            guard let self, result == .alertSecondButtonReturn, !model.busy, !model.syncing else { return }
            model.leave()
        }
    }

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
