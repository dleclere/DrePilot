import ServiceManagement
import SwiftUI

enum LoginItem {
    // Invoked once on explicit installation. An ordinary launch must respect
    // any subsequent change made in System Settings.
    static func enableForInstallation() {
        do {
            try setEnabled(true)
        } catch {
            NSLog("DrePilot could not register for login (%ld)", (error as NSError).code)
        }
        NSLog("DrePilot login item status %ld", SMAppService.mainApp.status.rawValue)
    }

    static func setEnabled(_ enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            if service.status != .enabled && service.status != .requiresApproval {
                try service.register()
            }
        } else if service.status == .enabled || service.status == .requiresApproval {
            try service.unregister()
        }
    }
}

struct LoginItemToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failed = false

    var body: some View {
        Toggle(isOn: Binding(get: { status == .enabled }, set: { enabled in
            do {
                try LoginItem.setEnabled(enabled)
                failed = false
            } catch { failed = true }
            status = SMAppService.mainApp.status
        })) {
            Text("Open DrePilot at login").frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(status == .requiresApproval)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
            failed = false
        }
        if status == .requiresApproval || failed {
            Note(status == .requiresApproval ? "Allow DrePilot in Login Items to finish setup." :
                    "macOS couldn’t change this setting. Check Login Items.")
            Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
        }
    }
}
