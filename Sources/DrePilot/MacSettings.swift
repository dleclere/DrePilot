import SwiftUI

/// Keep Mac preferences independent of the selected heater's capabilities.
/// Changes take effect immediately using the same preferences as the controls.
struct MacSettings: View {
    @ObservedObject var model: Controller
    @State private var confirmingSignOut = false
    let dismiss: () -> Void

    var body: some View {
        Form {
            Section("General") {
                LoginItemToggle().disabled(model.demo)
                Toggle("Show room temperature in menu bar", isOn: $model.showMenuTemperature)
                    .disabled(model.demo)
                Toggle("Warm dial glow when powered on", isOn: $model.glow)
            }
            if model.signedIn && !model.demo {
                Section("Account") {
                    LabeledContent("Dreo region", value: model.region)
                    LabeledContent("Heater", value: model.selected?.name ?? "No heater selected")
                    Button("Sign Out…") { confirmingSignOut = true }
                        .disabled(model.busy || model.syncing)
                }
            } else {
                Text(model.demo
                    ? "Preview uses simulated readings. Changes here won’t affect your saved settings."
                    : "Sign in to see your heater’s room temperature in the menu bar.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: model.signedIn && !model.demo ? 342 : 250)
        .alert(model.pendingTimer ? "Cancel the Mac timer and sign out?" : "Sign out of DrePilot?",
               isPresented: $confirmingSignOut) {
            Button("Cancel", role: .cancel) {}
            Button(model.pendingTimer ? "Cancel Timer and Sign Out" : "Sign Out", role: .destructive) {
                guard model.signedIn, !model.demo, !model.busy, !model.syncing else { return }
                model.leave()
                dismiss()
            }
        } message: {
            Text("The heater will keep its current settings.")
        }
    }
}
