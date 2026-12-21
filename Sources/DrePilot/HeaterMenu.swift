import SwiftUI
import ThermalCore

extension Controller {
    // A menu bar reading can be visible even when the main window is closed.
    // Only show a recent, confirmed room measurement from the selected device.
    func currentRoom(at now: Date) -> String? {
        currentReading(at: now)?.room.map(degrees)
    }

    func menuHeating(at now: Date) -> Bool {
        guard !demo, let r = currentReading(at: now), r.on == true, !r.device.isFan, !r.fanOnly else { return false }
        return currentHome(at: now)?.heating == true
    }

    var menuTemperature: String? {
        guard showMenuTemperature, !demo else { return nil }
        return currentRoom(at: Date())
    }

    var menuStatus: String { menuStatus(at: Date()) }

    func menuTooltip(at now: Date) -> String {
        if demo { return "Offline preview" }
        guard let device = selected, signedIn else {
            return signedIn || busy || restoring ? menuStatus(at: now) : "DrePilot controls"
        }
        var status = [heaterName(device), menuStatus(at: now)]
        if device.isFan, !changingPower, let current = currentReading(at: now), current.on == true,
           let speed = current.fanSpeed {
            status.append("Speed \(speed)")
        }
        return status.joined(separator: " · ")
    }

    private func menuStatus(at now: Date) -> String {
        if !signedIn {
            if restoring { return "Restoring your session…" }
            return busy ? "Signing in…" : "Sign in with Dreo or try the offline preview."
        }
        if renewing { return "Renewing session…" }
        if failedRead { return refreshing || busy ? "Reconnecting…" : "Reading unavailable" }
        guard let r = reading else { return inUse ? "Finding Dreo devices…" : "No paired heater or fan found" }
        if !r.online { return "Offline" }
        if currentReading(at: now) == nil { return "Reading out of date" }
        if changingPower { return r.on == true ? "Turning on…" : "Turning off…" }
        guard let on = r.on else { return "Power unknown" }
        if on && r.modeID != reported?.modeID { return "Switching to \(r.modeName)…" }
        if on && menuHeating(at: now) { return "\(r.modeName) · Heating" }
        if on && r.device.isFan && r.reportedMode == nil && r.modeID == nil { return "On" }
        return on ? r.modeName : "Standby"
    }

    var powerOnMessage: String {
        if demo { return "This only changes the offline preview." }
        let kind = selected?.isFan == true ? "fan" : "heater"
        return "The \(kind) can resume its previous settings. Make sure you’re present and the area around it is clear."
    }
}

struct HeaterMenu: View {
    static let width: CGFloat = 308
    @ObservedObject var model: Controller
    let signIn: () -> Void
    let close: () -> Void
    let resize: (CGSize) -> Void
    @State private var confirmID: String?
    @State private var lockChange: Bool?
    @AccessibilityFocusState private var confirmationFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let reading = model.reading {
                let current = model.currentReading(at: Date()) != nil
                header(reading, current: current)
                if !current && model.notice == nil && model.warning == nil {
                    Note("Right-click the menu bar icon and choose Refresh to check again.")
                }
                if current, reading.on == true, !reading.device.modes.isEmpty {
                    Divider()
                    modePicker(reading, modes: reading.device.modes)
                }
                if current && reading.device.isFan {
                    fanControls(reading)
                } else if current, reading.canSetTarget, let target = reading.preciseTarget {
                    HStack(spacing: 6) {
                        Text("Target")
                        Spacer()
                        step(-1, reading)
                        Text(degrees(target)).fontWeight(.medium).monospacedDigit()
                            .frame(minWidth: 55)
                            .accessibilityLabel("Target \(degrees(target))")
                        step(1, reading)
                    }
                } else if current, reading.on == true, reading.fanOnly {
                    if reading.fanSpeedRange != nil, reading.fanSpeed != nil {
                        NativeFanSpeedRow(model: model, reading: reading)
                    } else if let home = model.currentHome(at: Date()), let speed = home.fan {
                        FanSpeedPicker(model: model, deviceID: reading.device.id, speed: speed)
                    }
                }
                if current && !reading.device.isFan && !reading.swingOptions.isEmpty {
                    SwingModePicker(model: model, reading: reading)
                }
                if let summary = model.timerSummary(at: Date()) {
                    Label(summary, systemImage: "moon.stars")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if confirmID == reading.device.id, model.available(.power(true)) {
                    confirmation(reading)
                }
                if let lockChange, reading.device.isFan {
                    lockConfirmation(reading, value: lockChange)
                }
            } else {
                HStack {
                    deviceTitle
                    Spacer()
                    if !model.signedIn && !model.busy && !model.restoring {
                        Button("Sign In", action: signIn)
                    }
                }
                if model.notice == nil && model.warning == nil {
                    if model.signedIn && !model.inUse {
                        Note("No paired heater or fan found. Pair it in Dreo Home, then right-click the menu bar icon and choose Refresh.")
                    } else { Note(model.menuStatus) }
                }
            }
            if let message = model.notice ?? model.warning ?? model.event {
                Text(message).font(.callout).foregroundStyle(Color.copper).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 11)
        .frame(width: Self.width).fixedSize(horizontal: true, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
        .onAppear { Task { await model.tick() } }
        .onExitCommand {
            if lockChange != nil { lockChange = nil }
            else if confirmID != nil { confirmID = nil }
            else { close() }
        }
        .onChange(of: model.selected?.id) { _, _ in
            confirmID = nil
            lockChange = nil
        }
        .onChange(of: model.available(.power(true))) { _, enabled in if !enabled { confirmID = nil } }
    }

    @ViewBuilder private var deviceTitle: some View {
        if model.devices.count > 1 {
            HeaterChooser(model: model, compact: true)
        } else {
            Text(model.selected?.name ?? "DrePilot controls").font(.headline).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
        }
    }

    @ViewBuilder private func header(_ reading: Reading, current: Bool) -> some View {
        let now = Date()
        let room = model.currentRoom(at: now)
        let heating = model.menuHeating(at: now)
        let menuStatus = model.menuStatus
        let status = reading.device.isFan && menuStatus == reading.modeName && !reading.device.modes.isEmpty
            ? model.powerStatus(at: now) : menuStatus
        HStack(spacing: 6) {
            if reading.device.isFan {
                Image(systemName: reading.on == true && current ? "fan.fill" : "fan")
                    .accessibilityHidden(true)
            }
            deviceTitle
            if current && (reading.locked || model.changingLock) {
                Image(systemName: "lock.fill").accessibilityLabel("Child lock")
            }
            if model.demo { Text("Preview").foregroundStyle(.secondary).font(.caption) }
            Spacer(minLength: 0)
            if current, let on = reading.on {
                Toggle(reading.device.isFan ? "Fan power" : "Heater power", isOn: Binding(get: { on }, set: { value in
                    if value {
                        lockChange = nil
                        confirmID = reading.device.id
                    }
                    else { model.request(.power(false), for: reading.device.id) }
                }))
                .toggleStyle(.switch).labelsHidden().fixedSize()
                .disabled(confirmID != nil || !model.available(.power(!on)))
                .help(on ? "Turn off" : "Turn on…")
            }
        }
        HStack(spacing: 5) {
            if let room {
                Text("Room \(room)").monospacedDigit()
                Spacer(minLength: 2)
            }
            if heating && !model.changingPower {
                Image(systemName: "flame.fill").foregroundStyle(.orange).accessibilityHidden(true)
                Text("Heating")
            } else if room == nil || status != reading.modeName || reading.on != true {
                Text(status).foregroundStyle(.secondary)
            }
            if model.syncing && !model.changingPower {
                ProgressView().controlSize(.mini).accessibilityLabel("Syncing changes")
            }
        }.font(.body)
    }

    @ViewBuilder private func fanControls(_ reading: Reading) -> some View {
        let oscillation = reading.extras.first { $0.id == "swing_switch" || $0.id == "oscillate" }
        let settings = reading.extras.filter { $0.id != oscillation?.id }
        if reading.on == true && (reading.fanSpeed != nil || reading.fanSpeedRange != nil) {
            NativeFanSpeedRow(model: model, reading: reading)
        }
        if !reading.swingOptions.isEmpty {
            SwingModePicker(model: model, reading: reading)
        }
        if oscillation != nil || !settings.isEmpty {
            Divider()
            HStack {
                if let oscillation {
                    fanSwitch(oscillation, reading: reading).toggleStyle(.switch)
                }
                if !settings.isEmpty {
                    if oscillation != nil { Spacer(minLength: 2) }
                    Menu(oscillation == nil ? "Fan settings" : "More settings") {
                        ForEach(settings) { option in
                            fanSwitch(option, reading: reading)
                        }
                    }.menuStyle(.borderlessButton).fixedSize()
                }
            }
        }
    }

    private func fanSwitch(_ option: Extra, reading: Reading) -> some View {
        Toggle(isOn: Binding(get: { option.value }, set: { value in
            if option.id == "childlock_switch" {
                confirmID = nil
                lockChange = value
            } else { model.request(.toggle(option.id, value), for: reading.device.id) }
        })) {
            Label(option.name, systemImage: option.icon).lineLimit(1)
        }.disabled(!model.available(.toggle(option.id, !option.value)))
    }

    @ViewBuilder private func lockConfirmation(_ reading: Reading, value: Bool) -> some View {
        Divider()
        Text(value ? "Lock the fan controls?" : "Unlock the fan controls?")
            .font(.headline).accessibilityFocused($confirmationFocused)
            .onAppear { confirmationFocused = true }
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) { lockChange = nil }.keyboardShortcut(.cancelAction)
            Button(value ? "Lock" : "Unlock") {
                guard reading.device.id == model.selected?.id else { return }
                lockChange = nil
                model.request(.toggle("childlock_switch", value), for: reading.device.id)
            }.disabled(!model.available(.toggle("childlock_switch", value)))
        }
    }

    private func step(_ delta: Int, _ reading: Reading) -> some View {
        let unit = reading.fahrenheit && reading.nativeTarget != nil && model.fine ? "1°F" : "1°C"
        let description = (delta > 0 ? "Raise target by " : "Lower target by ") + unit
        return Button { model.adjust(by: delta, for: reading.device.id) } label: {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 36, height: 30).contentShape(Rectangle())
        }.buttonStyle(.borderless).disabled(!model.canAdjust(by: delta))
            .accessibilityLabel(description).help(description)
    }

    @ViewBuilder private func confirmation(_ reading: Reading) -> some View {
        Divider()
        VStack(alignment: .leading, spacing: 4) {
            Text("Turn on \(model.heaterName(reading.device))?").font(.headline)
            Note(model.powerOnMessage)
        }
        .accessibilityElement(children: .combine)
        .accessibilityFocused($confirmationFocused)
        .onAppear { confirmationFocused = true }
        HStack {
            Spacer()
            Button("Cancel", role: .cancel) { confirmID = nil }.keyboardShortcut(.cancelAction)
            Button("Turn on") {
                guard let id = confirmID, id == reading.device.id else { return }
                confirmID = nil
                model.request(.power(true), for: id)
            }
        }
    }

    @ViewBuilder private func modePicker(_ r: Reading, modes: [Mode]) -> some View {
        let current = modes.first { $0.id == r.modeID }
        let selection = Binding(get: { current?.id ?? "" }, set: { id in
            model.request(.mode(id), for: r.device.id)
        })
        let enabled = !model.changingPower && !model.changingLock && modes.contains { model.available(.mode($0.id)) }
        // Keep the common five modes one click away, with a menu for longer lists.
        if r.device.isFan {
            HStack {
                Text("Mode")
                Spacer(minLength: 5)
                Menu {
                    ForEach(modes) { mode in
                        Button { selection.wrappedValue = mode.id } label: {
                            if current?.id == mode.id { Label(mode.name, systemImage: "checkmark") }
                            else { Text(mode.name) }
                        }.disabled(!model.available(.mode(mode.id)))
                    }
                } label: {
                    Text(current?.name ?? "Choose mode").lineLimit(1)
                }.menuStyle(.borderlessButton).disabled(!enabled)
                    .accessibilityLabel("Mode").accessibilityValue(current?.name ?? "Unavailable")
            }
        } else if let index = modes.firstIndex(where: { $0.id == r.modeID }), modes.count <= 5,
           modes.allSatisfy({ $0.isFan || $0.name.count <= 4 }) {
            QuickSegments("Mode", titles: modes.map { $0.isFan ? "Fan" : $0.name }, selected: index) { newIndex in
                if modes.indices.contains(newIndex) { selection.wrappedValue = modes[newIndex].id }
            }.disabled(!enabled).frame(maxWidth: .infinity)
        } else {
            Picker("Mode", selection: selection) {
                if current == nil { Text("Choose mode").tag("").disabled(true) }
                ForEach(modes) { mode in Text(mode.name).tag(mode.id) }
            }.pickerStyle(.menu).disabled(!enabled)
        }
    }
}

/// An account with one device keeps its plain heading in Quick Controls.
struct HeaterChooser: View {
    @ObservedObject var model: Controller
    let compact: Bool

    var body: some View {
        Menu {
            if model.pendingTimer {
                Text("Finish or cancel the Mac timer before switching devices.")
                Divider()
            }
            ForEach(model.devices) { device in
                let name = model.heaterName(device) + " · " + device.model
                let selected = model.selected?.id == device.id
                Button {
                    Task { await model.choose(device) }
                } label: {
                    if selected { Label(name, systemImage: "checkmark") }
                    else { Label(name, systemImage: device.isFan ? "fan" : "heater.vertical") }
                }
                .disabled(selected || !model.canSwitchHeaters)
            }
            if !compact && !model.demo {
                Divider()
                Button("Find devices") { Task { await model.discover() } }.disabled(model.inUse)
            }
        } label: {
            Text(compact ? model.selected.map(model.heaterName) ?? "Devices" : "Devices")
                .font(compact ? .headline : .body).lineLimit(1).truncationMode(.middle)
        }
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: !compact, vertical: true)
        .accessibilityLabel("Choose device")
        .accessibilityValue(model.selected.map(model.heaterName) ?? "No device selected")
    }
}

struct FanSpeedPicker: View {
    @ObservedObject var model: Controller
    let deviceID: String
    let speed: Int

    var body: some View {
        let current = model.home.flatMap { $0.id == deviceID ? $0.fan : nil } ?? speed
        let range = model.currentHome(at: Date())?.fanRange
        HStack {
            Text("Fan speed")
            Spacer()
            if let range, range == 1...3 {
                QuickSegments("Fan speed", titles: ["F1", "F2", "F3"], selected: current - 1) { index in
                    model.requestHome(.fan(index + 1), for: deviceID)
                }
                .disabled(!range.contains { model.canSend(.fan($0)) })
                .frame(width: 156)
            } else if let range, range.count > 1 {
                Menu(current.formatted()) {
                    ForEach(range, id: \.self) { value in
                        Button(value.formatted()) { model.requestHome(.fan(value), for: deviceID) }
                            .disabled(!model.canSend(.fan(value)))
                    }
                }.fixedSize()
            } else {
                Text(current.formatted()).monospacedDigit()
            }
        }
    }
}

/// Give each segment the same hit area and align the outer edges with
/// the title and switch. Standard macOS tracking and keyboard behaviour.
private struct QuickSegments: NSViewRepresentable {
    let label: String
    let titles: [String]
    let selected: Int
    let select: (Int) -> Void
    @Environment(\.isEnabled) private var enabled

    init(_ label: String, titles: [String], selected: Int, select: @escaping (Int) -> Void) {
        self.label = label
        self.titles = titles
        self.selected = selected
        self.select = select
    }

    final class Coordinator: NSObject {
        var select: ((Int) -> Void)?
        @objc func changed(_ control: NSSegmentedControl) { select?(control.selectedSegment) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(labels: titles, trackingMode: .selectOne, target: context.coordinator,
                                         action: #selector(Coordinator.changed))
        control.segmentDistribution = .fillEqually
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setAccessibilityLabel(label)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.select = select
        if control.segmentCount != titles.count { control.segmentCount = titles.count }
        for (index, title) in titles.enumerated() where control.label(forSegment: index) != title {
            control.setLabel(title, forSegment: index)
        }
        control.isEnabled = enabled
        if control.selectedSegment != selected { control.selectedSegment = selected }
    }
}
