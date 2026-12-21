import SwiftUI
import ThermalCore

struct Panel<Content: View>: View {
    @Environment(\.drePilotLayout) private var layout
    let title: String
    let icon: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: layout.large ? 17 : 13) {
            Label {
                Text(title).font(.title3.weight(.semibold))
            } icon: {
                Image(systemName: icon).foregroundStyle(Color.copper).font(.title3)
            }.accessibilityAddTraits(.isHeader)
            content()
        }.padding(layout.large ? 25 : layout.tight ? 16 : 19).frame(maxWidth: .infinity, alignment: .topLeading)
            .contentPanel()
    }
}

struct Note: View {
    var text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true).lineSpacing(2)
    }
}

struct Comfort: View {
    @Environment(\.drePilotLayout) private var layout
    @ObservedObject var model: Controller
    let reading: Reading
    @State private var minutes = 30
    @State private var chooseSensor = false
    var body: some View {
        AdaptivePanels {
            VStack(spacing: 14) {
                Panel(title: timerTitle, icon: "moon.stars") { timer }
                if !reading.device.isFan || reading.room != nil {
                    Panel(title: "Room thermometer", icon: "thermometer.medium") {
                        if model.hasSensor {
                            HStack {
                                Text(model.external.map(degrees) ?? "Unavailable").font(.title2.weight(.medium))
                                Spacer()
                                if !model.demo { Button("Disconnect") { model.disconnectSensor() } }
                            }
                            Note(model.sensorError ?? "History shows both readings. The thermometer does not control the device.")
                        } else {
                            Note("Optional. Compare another sensor with this device in History whenever you have one.")
                            Button("Add a thermometer…") { chooseSensor = true }
                                .disabled(model.demo)
                        }
                    }
                }
            }
            if !reading.device.isFan {
                VStack(spacing: 14) {
                    Panel(title: "Mac alerts", icon: "bell") {
                        Toggle(isOn: $model.windowAlert) {
                            Text("Possible open window").frame(maxWidth: .infinity, alignment: .leading)
                        }
                            .onChange(of: model.windowAlert) { _, value in if value { Task { await model.requestAlerts() } } }
                        Note("Watch for a drop of 2°C in five minutes in Heat or Eco. Also use the heater’s own detection when available.")
                        Divider()
                        Toggle(isOn: $model.coldAlert) {
                            Text("Low room temperature").frame(maxWidth: .infinity, alignment: .leading)
                        }
                            .onChange(of: model.coldAlert) { _, value in if value { Task { await model.requestAlerts() } } }
                        Note("Warn at 5°C or below. This alert never starts heating.")
                    }
                    Note("Keep DrePilot running and your Mac awake for live readings and alerts.")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
            }
        }.toggleStyle(.switch).controlSize(.regular)
            .font(.body).sheet(isPresented: $chooseSensor) { FormSheet(layout: layout, width: 460) { SensorSetup(model: model) } }
    }

    private var timerTitle: String {
        if model.localEnd != nil || !model.linked { return "Mac sleep timer" }
        if model.currentHome(at: Date()) == nil { return "Sleep timer" }
        return model.home?.timerOff == nil ? "Mac sleep timer" : "Heater sleep timer"
    }

    @ViewBuilder private var timer: some View {
        let onboard = model.home?.timerOff != nil && model.localEnd == nil
        let running = (model.home?.timerOff ?? 0) > 0
        let anyTimer = running || model.localEnd != nil
        let range = onboard ? (model.home?.timerMinutes ?? HomeAction.minutes) : HomeAction.minutes
        let duration = min(minutes, range.upperBound)
        let enabled = onboard ? model.canSend(.timer(duration)) : model.canStartMacTimer
        let waiting = model.localEnd == nil && model.linked && model.currentHome(at: Date()) == nil
        if waiting {
            Label("Waiting for a current timer reading", systemImage: "clock.arrow.circlepath")
                .font(.headline)
        } else if anyTimer {
            if let end = model.localEnd ?? model.home?.offDate, end > Date() {
                Text((model.changingTimer ? "Setting for " : "Off at ") + end.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 31, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.75)
                Text(end, style: .timer).monospacedDigit().font(.title3).foregroundStyle(Color.dim)
            } else if model.localEnd != nil {
                Text("Waiting to confirm power off…").font(.headline)
            } else { Text("Heater reports a \(model.home?.timerOff ?? 0) min timer").font(.headline) }
            Button(model.localEnd == nil ? "Cancel heater timer" : "Cancel Mac timer") {
                if model.localEnd != nil { model.cancelMacTimer() }
                else { model.requestHome(.timer(0), for: reading.device.id) }
            }.disabled(model.localEnd == nil && !model.canSend(.timer(0)))
        } else {
            HStack {
                Text("\(duration) min").font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                Stepper("Minutes", value: Binding(get: { duration }, set: { minutes = $0 }), in: range).labelsHidden()
                Spacer()
                Menu("Presets") {
                    ForEach([5, 10, 15, 30, 45, 60, 90, 120, 180, 240, 360, 480, 600].filter(range.contains), id: \.self) { m in
                        Button("\(m) min") { minutes = m }
                    }
                }.fixedSize()
            }
            Slider(value: Binding(get: { Double(duration) }, set: { minutes = Int($0.rounded()) }),
                   in: 1...Double(range.upperBound)).accessibilityLabel("Timer minutes")
            Button {
                if onboard { model.requestHome(.timer(duration), for: reading.device.id) }
                else { model.startMacTimer(duration) }
            } label: {
                Label(onboard ? "Start heater timer" : "Start Mac timer", systemImage: "timer")
                    .frame(maxWidth: .infinity)
            }.primaryAction().disabled(!enabled)
        }
        if model.changingTimer {
            Note(running ? "Waiting for the heater to confirm the countdown. Keep DrePilot open until it’s confirmed." : "Waiting for the heater to confirm cancellation.")
        } else if waiting {
            Note("Refresh with ⌘R to check Dreo Home before changing a timer. An existing heater timer may still be running.")
        } else if !anyTimer && (model.currentReading(at: Date()) == nil || reading.on != true || reading.locked) {
            Note("The device must be online, on and unlocked to set a timer.")
        } else if running && reading.locked {
            Note("Unlock the heater in Controls to cancel this timer.")
        } else if (!anyTimer && !enabled) || (running && model.localEnd == nil && !model.canSend(.timer(0))) {
            Note("Timer controls are unavailable. Refresh with ⌘R to check the device.")
        } else if onboard {
            Note(running ? "The heater runs this timer even if you quit DrePilot." : "Once Dreo confirms the timer, it runs on the heater even if you quit DrePilot.")
        } else {
            Note("DrePilot sends one off request. Keep the Mac awake, online and signed in with DrePilot running. Quitting cancels this timer.")
        }
    }
}

private struct SensorSetup: View {
    @ObservedObject var model: Controller
    @Environment(\.dismiss) var dismiss
    @State private var source = ""
    @State private var pickedFile: URL?
    @State private var token = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add a thermometer").font(.title2.bold())
            Note("Use a Home Assistant entity state URL, an HTTPS temperature feed or a local file. DrePilot reads it once a minute for this session.")
            HStack {
                TextField("https://…/api/states/sensor.room", text: $source)
                Button("Choose file…") {
                    let picker = NSOpenPanel()
                    picker.canChooseDirectories = false
                    picker.allowsMultipleSelection = false
                    if picker.runModal() == .OK, let url = picker.url {
                        pickedFile = url
                        source = url.absoluteString
                        token = ""
                    }
                }
            }
            SecureField("Optional bearer token", text: $token)
            Note("Use a trusted source. Files can contain a number in °C or JSON such as {\"temperature\": 20.5, \"unit\": \"C\"}. HTTP is limited to this Mac.")
            if let error = model.sensorError { Text(error).foregroundStyle(Color.copper) }
            HStack {
                Spacer()
                Button("Cancel") { model.disconnectSensor(); dismiss() }.keyboardShortcut(.cancelAction)
                Button("Connect") {
                    Task {
                        await model.attachSensor(source: source, token: token, pickedFile: pickedFile)
                        if model.hasSensor { token = ""; dismiss() }
                    }
                }.keyboardShortcut(.defaultAction).disabled(model.sensorBusy || source.isEmpty)
            }
        }.textFieldStyle(.roundedBorder).controlSize(.large)
    }
}
