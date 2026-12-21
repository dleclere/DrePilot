import SwiftUI

enum DrePilotLinks {
    static let privacy = URL(string: "https://dleclere.github.io/DrePilot/privacy.html")!
    static let support = URL(string: "https://dleclere.github.io/DrePilot/support.html")!
}

/// Keep Mac preferences independent of the selected device's capabilities.
/// Changes take effect immediately using the same preferences as the controls.
struct MacSettings: View {
    @ObservedObject var model: Controller
    @State private var confirmingSignOut = false
    #if SWIFT_PACKAGE
    @State private var checking = false
    @State private var releaseResult: ReleaseCheck.Result?
    @State private var releaseFailed = false
    #endif
    let dismiss: () -> Void

    var body: some View {
        Form {
            Section("General") {
                LoginItemToggle().disabled(model.demo)
                Toggle("Show room temperature in menu bar", isOn: $model.showMenuTemperature)
                    .disabled(model.demo)
                if model.selected?.isFan != true {
                    Toggle("Warm dial glow when powered on", isOn: $model.glow)
                }
                HStack {
                    Link("Privacy Policy", destination: DrePilotLinks.privacy)
                    Spacer()
                    Link("DrePilot Support", destination: DrePilotLinks.support)
                }
            }
            #if SWIFT_PACKAGE
            Section("Updates") {
                LabeledContent("DrePilot " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")) {
                    Button("Check for Updates") { checkForUpdates() }
                        .disabled(checking)
                        .accessibilityHint("Checks the official DrePilot releases on GitHub")
                }
                if checking {
                    ProgressView("Checking for updates…")
                        .controlSize(.small)
                } else if let releaseResult {
                    switch releaseResult {
                    case .current(let version):
                        Text("DrePilot \(version.description) is up to date.")
                    case .available(let version, let url):
                        Text("DrePilot \(version.description) is available.")
                        Link("Open Official Release", destination: url)
                        Text("Download the ZIP and open it. Quit DrePilot, then replace the app in Applications with the signed copy.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else if releaseFailed {
                    Text("Couldn’t check for updates. Check your connection and try again.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            #endif
            if model.signedIn && !model.demo {
                Section("Account") {
                    LabeledContent("Dreo region", value: model.region)
                    LabeledContent("Device", value: model.selected.map(model.heaterName) ?? "No device selected")
                    if model.autoRenewalEnabled {
                        Button("Turn Off Automatic Renewal") { model.disableRenewal() }
                            .disabled(model.inUse)
                    }
                    Button("Sign Out…") { confirmingSignOut = true }
                        .disabled(model.busy || model.syncing || model.renewing)
                }
            } else {
                Text(model.demo
                    ? "Preview uses simulated readings. Changes here won’t affect your saved settings."
                    : "Sign in to control a Dreo heater or fan from the menu bar.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: settingsHeight)
        .alert(model.pendingTimer ? "Cancel the Mac timer and sign out?" : "Sign out of DrePilot?",
               isPresented: $confirmingSignOut) {
            Button("Cancel", role: .cancel) {}
            Button(model.pendingTimer ? "Cancel Timer and Sign Out" : "Sign Out", role: .destructive) {
                guard model.signedIn, !model.demo, !model.busy, !model.syncing, !model.renewing else { return }
                model.leave()
                dismiss()
            }
        } message: {
            Text("The device will keep its current settings.")
        }
    }

    private var settingsHeight: CGFloat {
        #if SWIFT_PACKAGE
        return model.signedIn && !model.demo ? 512 : 384
        #else
        return model.signedIn && !model.demo ? 382 : 290
        #endif
    }

    #if SWIFT_PACKAGE
    private func checkForUpdates() {
        guard !checking else { return }
        releaseResult = nil
        releaseFailed = false
        guard let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            releaseFailed = true
            return
        }
        checking = true
        Task { @MainActor in
            defer { checking = false }
            do {
                releaseResult = try await ReleaseCheck.check(current: current)
            } catch {
                releaseFailed = true
            }
        }
    }
    #endif
}
