import SwiftUI
import ThermalCore

struct DeviceDetails: View {
    @Environment(\.drePilotLayout) private var layout
    @ObservedObject var model: Controller
    let reading: Reading
    @State private var loginDevice: Heater?
    @State private var calibration: Calibration?

    private struct Calibration {
        let deviceID: String
        let offset: Int
    }

    var body: some View {
        let liveHome = reading.device.isFan ? nil : model.currentHome(at: Date())
        let projected = model.home.flatMap { $0.id == reading.device.id ? $0 : nil }
        let diagnostics = liveHome.map(homeDiagnostics) ?? []
        AdaptivePanels {
            VStack(spacing: 14) {
                if !reading.device.isFan {
                    homeConnection(live: liveHome, hasDiagnostics: !diagnostics.isEmpty)
                    if let liveHome, liveHome.offset != nil || liveHome.window != nil {
                        preferences(offset: liveHome.offset.map { projected?.offset ?? $0 },
                                    window: liveHome.window.map { projected?.window ?? $0 })
                    }
                }
                deviceCapabilities
            }
            Panel(title: "Diagnostics", icon: "waveform.path.ecg") {
                let reading = model.reported ?? self.reading
                detail("Model", reading.device.model)
                let live = model.currentReading(at: Date())
                detail("Cloud", live != nil ? "Connected" : "Unavailable")
                if !reading.device.isFan || reading.room != nil { detail("Room", live?.room.map(degrees) ?? "—") }
                if live?.on == true, let mode = live?.modeID, !mode.isEmpty { detail("Mode", reading.modeName) }
                if live?.on == true, let speed = live?.fanSpeed { detail("Fan speed", speed.formatted()) }
                detail("Power", yesNo(live?.on, "On", "Standby"))
                if let lock = live?.extras.first(where: { $0.id == "childlock_switch" }) {
                    detail("Child lock", lock.value ? "On" : "Off")
                }
                if !diagnostics.isEmpty {
                    Divider()
                    ForEach(diagnostics, id: \.label) { row in detail(row.label, row.value) }
                }
                if let version = liveHome?.module ?? reading.device.moduleVersion { detail("Module firmware", version) }
                if let version = liveHome?.mcu ?? reading.device.mcuVersion { detail("Device firmware", version) }
            }
        }.controlSize(.regular).font(.body)
        .onChange(of: model.selected?.id) { _, _ in
            loginDevice = nil
            calibration = nil
        }
        .sheet(item: $loginDevice) { device in
            FormSheet(layout: layout, width: 450) { HomeSignIn(model: model, device: device) }
        }
        .alert("Change heater calibration?", isPresented: Binding(get: { calibration != nil },
                set: { if !$0 { calibration = nil } }), presenting: calibration) { change in
            Button("Cancel", role: .cancel) {}
            Button("Set calibration") { model.requestHome(.offset(change.offset), for: change.deviceID) }
        } message: { change in
            Text("Set a correction of \(degrees(Double(change.offset) / 2)) on the heater. This may affect how it maintains the room temperature.")
        }
    }

    private var deviceCapabilities: some View {
        Panel(title: reading.device.family.rawValue, icon: reading.device.isFan ? "fan" : "heater.vertical") {
            Text(model.heaterName(reading.device)).font(.headline)
            if let range = reading.device.speedRange {
                detail("Fan speeds", "\(range.lowerBound)–\(range.upperBound)")
            }
            if !reading.device.modes.isEmpty {
                Text("Modes").fontWeight(.medium)
                Note(reading.device.modes.map(\.name).joined(separator: ", "))
            }
            if !reading.extras.isEmpty || !reading.swingOptions.isEmpty {
                Text("Settings").fontWeight(.medium)
                Note((reading.extras.map(\.name) + (reading.swingOptions.isEmpty ? [] : ["Oscillation mode"])).joined(separator: ", "))
            }
            Divider()
            Note("Controls depend on what this device shares with DrePilot. For additional settings, open Dreo Home.")
        }
    }

    private func homeConnection(live: HomeState?, hasDiagnostics: Bool) -> some View {
        Panel(title: "Dreo Home", icon: "link") {
            if model.linked {
                HStack {
                    Circle().fill(live != nil ? Color.green : Color.dim).frame(width: 8, height: 8)
                    Text(model.demo ? "Simulated connection" : "Account linked").font(.headline)
                    Spacer()
                    if !model.demo {
                        Button("Disconnect") { model.disconnectHome() }.disabled(model.inUse)
                    }
                }
                if let live {
                    Note(homeSummary(live, hasDiagnostics: hasDiagnostics))
                    Note("Last read \(live.time.formatted(date: .omitted, time: .standard)). Disconnecting leaves heater settings in place.")
                } else {
                    Note("Waiting for a current Dreo Home reading from this heater.")
                }
            } else {
                Note("Connect to check this heater for additional controls and diagnostics.")
                Button("Connect Dreo Home…") { loginDevice = reading.device }.primaryAction().disabled(model.inUse)
            }
            if let error = model.homeError { Text(error).foregroundStyle(Color.copper).font(.callout) }
        }
    }

    private func homeSummary(_ state: HomeState, hasDiagnostics: Bool) -> String {
        let features: [String?] = [
            state.element != nil ? "heating activity" : nil,
            state.offset != nil ? "calibration" : nil,
            state.window != nil ? "open-window detection" : nil,
            state.hasFan ? (state.fanRange == nil ? "fan speed readings" : "fan speed") : nil,
            state.timerOff != nil ? "a heater shutoff timer" : nil
        ]
        let controls = features.compactMap { $0 }
        if !controls.isEmpty {
            return "This heater reports support for \(controls.formatted(.list(type: .and)))."
        }
        if hasDiagnostics || state.module != nil || state.mcu != nil {
            return "This heater reports diagnostics through Dreo Home."
        }
        return "Dreo Home hasn’t reported any extra controls or diagnostics for this heater."
    }

    private func preferences(offset: Int?, window: Bool?) -> some View {
        Panel(title: "Heater preferences", icon: "slider.horizontal.3") {
            if let offset {
                HStack {
                    Text("Calibration").fontWeight(.medium)
                    Spacer()
                    Menu(degrees(Double(offset) / 2)) {
                        ForEach(-4...4, id: \.self) { value in
                            Button(degrees(Double(value) / 2)) {
                                calibration = Calibration(deviceID: reading.device.id, offset: value)
                            }.disabled(!model.canSend(.offset(value)))
                        }
                    }.fixedSize()
                }
                Note("DrePilot can adjust the heater’s temperature correction by up to 2°C in either direction.")
            }
            if let window {
                if offset != nil { Divider() }
                Toggle(isOn: Binding(get: { window }, set: { value in
                    model.requestHome(.window(value), for: reading.device.id)
                })) {
                    Text("Open-window detection").frame(maxWidth: .infinity, alignment: .leading)
                }.toggleStyle(.switch).disabled(!model.canSend(.window(!window)))
                Note("Changes the heater’s own setting. Choose Mac notifications in Timer & alerts.")
            }
            if reading.locked { Note("Child lock is on. Unlock in Controls to change heater settings.") }
        }
    }

    private func homeDiagnostics(_ state: HomeState) -> [(label: String, value: String)] {
        let rows: [(String, String?)] = [
            ("Heating element", state.element.map { $0 ? "Active" : "Idle" }),
            ("Cooldown", state.cooldown.map { $0 == 0 ? "Inactive" : "Reported \($0)" }),
            ("Fault", state.fault.map { $0 == 0 ? "None reported" : "Code \($0)" }),
            ("Window detected", state.detected.map { $0 ? "Yes" : "No" }),
            ("Schedule enabled", state.schedule.map { $0 ? "Yes" : "No" }),
            ("On timer", state.timerOn.map(timer)),
            ("Off timer", state.timerOff.map(timer)),
            ("Wi-Fi", state.signal.map { "\($0) dBm" }),
            ("Network latency", state.latency.map { "\($0) ms" })
        ]
        return rows.compactMap { label, value in value.map { (label, $0) } }
    }

    private func yesNo(_ flag: Bool?, _ yes: String = "Yes", _ no: String = "No") -> String {
        flag.map { $0 ? yes : no } ?? "—"
    }
    private func timer(_ minutes: Int) -> String { minutes > 0 ? "\(minutes) min" : "Off" }
    private func detail(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.dim)
            Spacer()
            Text(value).fontWeight(.medium).monospacedDigit().lineLimit(1).textSelection(.enabled)
        }.font(.body)
    }
}

private struct HomeSignIn: View {
    @ObservedObject var model: Controller
    let device: Heater
    @Environment(\.dismiss) var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var remember = false
    @State private var autoRenew = false
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Connect Dreo Home", systemImage: "link").font(.title2.bold())
            Note("This optional community integration uses a separate Dreo session in \(model.region). Sign in to the account with \(model.heaterName(device)). DrePilot will find the heater and check which features it reports.")
            TextField("Dreo email", text: $email).textContentType(.username)
            SecureField("Dreo password", text: $password).textContentType(.password)
            if model.canRememberHome {
                Toggle("Keep this extra session in Keychain", isOn: $remember)
            }
            RenewalOption(enabled: $autoRenew)
            Note("The password goes through Dreo’s sign-in protocol and is never saved. Connecting only reads device details.")
            if let error = model.homeError { Text(error).foregroundStyle(Color.copper) }
            HStack {
                if model.busy { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.busy)
                Button("Connect") {
                    let value = password
                    password = ""
                    Task {
                        guard model.selected?.id == device.id else { return }
                        await model.connectHome(email: email, password: value, remember: remember, autoRenew: autoRenew)
                        if model.linked, model.selected?.id == device.id { dismiss() }
                    }
                }.keyboardShortcut(.defaultAction)
                    .disabled(!email.contains("@") || password.isEmpty || model.inUse || model.selected?.id != device.id)
            }
        }.controlSize(.large).textFieldStyle(.roundedBorder)
            .interactiveDismissDisabled(model.busy)
    }
}
