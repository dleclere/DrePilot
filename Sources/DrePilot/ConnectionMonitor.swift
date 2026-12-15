import AppKit
import Network

/// Network notifications and wake often arrive in a burst. Mark the old
/// reading unavailable immediately, then let the new route settle once.
@MainActor
final class ConnectionMonitor {
    private let monitor = NWPathMonitor()
    private weak var model: Controller?
    private var observers: [NSObjectProtocol] = []
    private var lastPath: NWPath?
    private var sleeping = false
    private var settle: Task<Void, Never>?

    init(_ model: Controller) {
        self.model = model
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated { self?.receive(note.name) }
            })
        }
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async { self?.receive(path) }
        }
        monitor.start(queue: DispatchQueue(label: "DrePilot.network"))
    }

    private func receive(_ path: NWPath) {
        guard path != lastPath else { return }
        let initial = lastPath == nil
        lastPath = path
        // Launch already does a read. The initial satisfied report isn't a change.
        if !initial || path.status == .unsatisfied { changed() }
    }

    private func receive(_ name: Notification.Name) {
        if name == NSWorkspace.willSleepNotification { sleeping = true }
        else if name == NSWorkspace.didWakeNotification { sleeping = false }
        changed()
    }

    private func changed() {
        settle?.cancel()
        model?.connectionInterrupted()
        // A requiresConnection path can be activated by an ordinary request.
        guard !sleeping, lastPath?.status != .unsatisfied else { return }
        settle = Task { [weak model] in
            do { try await Task.sleep(for: .milliseconds(750)) } catch { return }
            await model?.connectionRestored()
        }
    }

    deinit {
        monitor.cancel()
        settle?.cancel()
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }
}
