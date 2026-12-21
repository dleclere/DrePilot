import SwiftUI
import ThermalCore

struct DeviceDetails: View {
    @Environment(\.drePilotLayout) private var layout
    @ObservedObject var model: Controller
    let reading: Reading
    @State private var showLogin = false
    @State private var offset: Int?
    private var home: HomeState? { model.home }

    var body: some View {
        AdaptivePanels {
            if reading.device.isAtom {
                VStack(spacing: 14) {
                    Panel(title: "Dreo Home", icon: "link") {
                        if model.linked {
                            HStack {
                                Circle().fill(home?.online == true ? Color.green : Color.dim).frame(width: 8, height: 8)
                                Text(model.demo ? "Simulated connection" : "Extra controls linked").font(.headline)
                                Spacer()
                                if !model.demo {
                                    Button("Disconnect") { model.disconnectHome() }.disabled(model.inUse)
                                }
                            }
                            if let h = home {
                                Note("Last read \(h.time.formatted(date: .omitted, time: .standard)). Disconnecting leaves heater settings in place.")
                            }
                        } else {
                            Note("Connect to turn the menu bar icon orange while the heating element is active. This also enables supported timers, calibration, fan speeds and window detection.")
                            Button("Connect Dreo Home…") { showLogin = true }.primaryAction().disabled(model.inUse)
                        }
                        if let error = model.homeError { Text(error).foregroundStyle(Color.copper).font(.callout) }
                    }
                    Panel(title: "Heater preferences", icon: "slider.horizontal.3") {
                        if let current = home?.offset {
                            HStack {
                                Text("Calibration").fontWeight(.medium)
                                Spacer()
                                Menu(degrees(Double(current) / 2)) {
                                    ForEach(-4...4, id: \.self) { v in
                                        Button(degrees(Double(v) / 2)) { offset = v }
                                            .disabled(!model.canSend(.offset(v)))
                                    }
                                }.fixedSize()
                            }
                            Note("Adjust the heater’s room reading by up to 2°C. It already includes this correction.")
                        } else { Note(model.linked ? "No calibration value reported." : "Link Dreo Home to check calibration and window detection.") }
                        if let window = home?.window {
                            Divider()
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
            } else {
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
                if let h = model.currentHome(at: Date()) {
                    Divider()
                    detail("Heating element", yesNo(h.element, "Active", "Idle"))
                    detail("Cooldown", h.cooldown.map { $0 == 0 ? "Inactive" : "Reported \($0)" } ?? "—")
                    detail("Fault", h.fault.map { $0 == 0 ? "None reported" : "Code \($0)" } ?? "—")
                    detail("Window detected", yesNo(h.detected))
                    detail("Schedule enabled", yesNo(h.schedule))
                    detail("On / off timers", timer(h.timerOn) + " / " + timer(h.timerOff))
                    if let signal = h.signal { detail("Wi-Fi", "\(signal) dBm") }
                    if let latency = h.latency { detail("Network latency", "\(latency) ms") }
                } else if reading.device.isAtom { Note("Dreo Home can report element activity, cooldown, faults, schedule and timer status.") }
                if let version = home?.module ?? reading.device.moduleVersion { detail("Module firmware", version) }
                if let version = home?.mcu ?? reading.device.mcuVersion { detail("Device firmware", version) }
            }
        }.controlSize(.regular).font(.body)
        .sheet(isPresented: $showLogin) { FormSheet(layout: layout, width: 450) { HomeSignIn(model: model) } }
        .alert("Change heater calibration?", isPresented: Binding(get: { offset != nil },
                set: { if !$0 { offset = nil } }), presenting: offset) { v in
            Button("Cancel", role: .cancel) {}
            Button("Set calibration") { model.requestHome(.offset(v), for: reading.device.id) }
        } message: { v in
            Text("Set a correction of \(degrees(Double(v) / 2)) on the heater. This may affect how it maintains the room temperature.")
        }
    }

    private func yesNo(_ flag: Bool?, _ yes: String = "Yes", _ no: String = "No") -> String {
        flag.map { $0 ? yes : no } ?? "—"
    }
    private func timer(_ n: Int?) -> String { n.map { $0 > 0 ? "\($0) min" : "Off" } ?? "—" }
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
    @Environment(\.dismiss) var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var remember = false
    @State private var autoRenew = false
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Connect Dreo Home", systemImage: "link").font(.title2.bold())
            Note("This optional community integration uses a separate Dreo session in \(model.region). Sign in to the account with this Atom 316S. DrePilot will check for the same heater before enabling controls.")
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
                        await model.connectHome(email: email, password: value, remember: remember, autoRenew: autoRenew)
                        if model.linked { dismiss() }
                    }
                }.keyboardShortcut(.defaultAction).disabled(!email.contains("@") || password.isEmpty || model.inUse)
            }
        }.controlSize(.large).textFieldStyle(.roundedBorder)
            .interactiveDismissDisabled(model.busy)
    }
}
