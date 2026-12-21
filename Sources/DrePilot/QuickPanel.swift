import AppKit
import Combine
import SwiftUI

/// A key-capable, nonactivating menu panel. Keep its top edge anchored
/// when the device mode, a confirmation, or a diagnostic changes its height.
@MainActor
final class QuickPanel: NSPanel {
    private weak var anchor: NSStatusBarButton?
    private let host: NSHostingController<HeaterMenu>
    private var outsideClick: Any?
    private var localClick: Any?
    private var environmentChanges: AnyCancellable?
    private var measured = NSSize.zero
    var dismiss: (() -> Void)?
    var shortcut: ((NSEvent) -> Bool)?
    var controls: NSView { host.view }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(anchor: NSStatusBarButton, content: HeaterMenu) {
        self.anchor = anchor
        host = NSHostingController(rootView: content)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        collectionBehavior = [.transient, .moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        appearance = NSApp.appearance
        title = "DrePilot controls"
        host.sizingOptions = []
        let view = host.view
        view.autoresizingMask = [.width, .height]
        let material = NSVisualEffectView()
        material.material = .menu
        material.blendingMode = .behindWindow
        material.state = .active
        // A material mask also shapes the window shadow. Layer clipping
        // alone leaves the rectangular backdrop visible at the corners.
        let mask = NSImage(size: NSSize(width: 33, height: 33), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 16, yRadius: 16).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        material.maskImage = mask
        material.addSubview(view)
        contentView = material
    }

    // Status panels line up with the item's leading edge. Flip the
    // alignment when the panel would run past the right of this display.
    static func placement(anchor: NSRect, screen: NSRect, size: NSSize) -> NSRect {
        let leading = anchor.minX + size.width <= screen.maxX - 6 ? anchor.minX : anchor.maxX - size.width
        let x = min(max(screen.minX + 6, leading), screen.maxX - size.width - 6)
        return NSRect(x: x.rounded(), y: anchor.minY - 5 - size.height, width: size.width, height: size.height)
    }

    func position(size: NSSize? = nil) {
        if let size { measured = NSSize(width: ceil(size.width), height: ceil(size.height)) }
        guard let anchor, let window = anchor.window, let screen = window.screen, measured.height > 0 else { return }
        let rect = window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let target = Self.placement(anchor: rect, screen: screen.frame, size: measured)
        guard frame != target else { return }
        setFrame(target, display: true)
        if let contentView { host.view.frame = contentView.bounds }
        invalidateShadow()
    }

    func present() {
        position(size: host.sizeThatFits(in: CGSize(width: HeaterMenu.width, height: 1024)))
        makeKeyAndOrderFront(nil)
        // Mouse-only monitoring leaves keyboard input in other apps private.
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
            self?.dismiss?()
        }
        localClick = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self else { return event }
            if event.window !== self && event.window !== anchor?.window && event.window?.parent !== self {
                dismiss?()
            }
            return event
        }
        // A keyboard app switch or display change can leave the panel
        // floating over a different workspace without a mouse event.
        let workspace = NSWorkspace.shared.notificationCenter
        environmentChanges = Publishers.Merge4(
            workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification),
            workspace.publisher(for: NSWorkspace.didActivateApplicationNotification),
            workspace.publisher(for: NSWorkspace.willSleepNotification),
            NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
        ).receive(on: DispatchQueue.main).sink { [weak self] _ in self?.dismiss?() }
    }

    func hide() {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        if let localClick { NSEvent.removeMonitor(localClick) }
        outsideClick = nil
        localClick = nil
        environmentChanges = nil
        orderOut(nil)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if shortcut?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { dismiss?() }
}
