import SwiftUI
import ThermalCore

extension Controller {
    // A menu bar reading can be visible even when the main window is closed.
    // Only show a recent, confirmed room measurement from the selected device.
    func currentRoom(at now: Date) -> String? {
        guard signedIn, !failedRead, let reported, reported.online,
              selected?.id == reported.device.id, (0...45).contains(now.timeIntervalSince(reported.time)),
              let room = reported.room else { return nil }
        return degrees(room)
    }

    // Use confirmed snapshots from the same heater. A pending command, mode
    // selection or temperature difference cannot prove the element is active.
    func menuHeating(at now: Date) -> Bool {
        guard signedIn, !demo, !failedRead, linked, let r = reported,
              selected?.id == r.device.id, r.online, r.on == true, !r.fanOnly,
              let h = reportedHome, h.id == r.device.id, h.heating else { return false }
        return (0...45).contains(now.timeIntervalSince(r.time)) &&
            (0...45).contains(now.timeIntervalSince(h.time))
    }

    var menuTemperature: String? {
        guard showMenuTemperature, !demo else { return nil }
        return currentRoom(at: Date())
    }

    var menuStatus: String { menuStatus(at: Date()) }

    func menuTooltip(at now: Date) -> String {
        if demo { return "Offline preview" }
        guard let name = selected?.name, signedIn else {
            return signedIn || busy || restoring ? menuStatus(at: now) : "Heater controls"
        }
        return [name, menuStatus(at: now)].joined(separator: " · ")
    }

    private func menuStatus(at now: Date) -> String {
        if !signedIn {
            if restoring { return "Restoring your session…" }
            return busy ? "Signing in…" : "Sign in to see your heater."
        }
        if renewing { return "Renewing session…" }
        if failedRead { return refreshing || busy ? "Reconnecting…" : "Reading unavailable" }
        guard let r = reading else { return inUse ? "Finding your heater…" : "No heater selected" }
        if !r.online { return "Offline" }
        if !demo && !(0...45).contains(now.timeIntervalSince(r.time)) { return "Reading out of date" }
        if changingPower { return r.on == true ? "Turning on…" : "Turning off…" }
        guard let on = r.on else { return "Power unknown" }
        if on && r.modeID != reported?.modeID { return "Switching to \(r.modeName)…" }
        if on && menuHeating(at: now) { return "\(r.modeName) · Heating" }
        return on ? r.modeName : "Standby"
    }

    var powerOnMessage: String {
        demo ? "This only changes the offline preview." :
            "The heater can resume its previous settings. Make sure you’re present and the area around it is clear."
    }
}

struct HeaterMenu: View {
    static let width: CGFloat = 308
    @ObservedObject var model: Controller
    let signIn: () -> Void
    let close: () -> Void
    let resize: (CGSize) -> Void
    @State private var confirmID: String?
    @AccessibilityFocusState private var confirmationFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let reading = model.reading {
                header(reading)
                if reading.on == true, !reading.device.modes.isEmpty {
                    Divider()
                    modePicker(reading, modes: reading.device.modes)
                }
                if reading.canSetTarget, !model.failedRead, reading.online, let target = reading.preciseTarget {
                    HStack(spacing: 6) {
                        Text("Target")
                        Spacer()
                        step(-1, reading)
                        Text(degrees(target)).fontWeight(.medium).monospacedDigit()
                            .frame(minWidth: 55)
                            .accessibilityLabel("Target \(degrees(target))")
                        step(1, reading)
                    }
                } else if reading.on == true, reading.fanOnly, let home = model.home, home.hasFan, let speed = home.fan {
                    HStack {
                        Text("Fan speed")
                        Spacer()
                        QuickSegments("Fan speed", titles: ["F1", "F2", "F3"], selected: speed - 1) { index in
                            model.requestHome(.fan(index + 1), for: reading.device.id)
                        }
                            .disabled(!(1...3).contains { model.canSend(.fan($0)) })
                            .frame(width: 156)
                    }
                }
                if let end = model.localEnd ?? model.home?.offDate, end > Date() {
                    Label("Off at " + end.formatted(date: .omitted, time: .shortened), systemImage: "moon.stars")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if confirmID == reading.device.id, model.available(.power(true)) {
                    confirmation(reading)
                }
            } else {
                HStack {
                    Text(model.selected?.name ?? "Heater controls").font(.headline)
                    Spacer()
                    if !model.signedIn && !model.busy && !model.restoring {
                        Button("Sign In", action: signIn)
                    }
                }
                if model.notice == nil && model.warning == nil { Note(model.menuStatus) }
            }
            if let message = model.notice ?? model.warning ?? model.event {
                Text(message).font(.callout).foregroundStyle(Color.copper).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14).padding(.top, 9).padding(.bottom, 11)
        .frame(width: Self.width).fixedSize(horizontal: true, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
        .onAppear { Task { await model.tick() } }
        .onExitCommand { if confirmID != nil { confirmID = nil } else { close() } }
        .onChange(of: model.selected?.id) { _, _ in confirmID = nil }
        .onChange(of: model.available(.power(true))) { _, enabled in if !enabled { confirmID = nil } }
    }

    @ViewBuilder private func header(_ reading: Reading) -> some View {
        let now = Date()
        let room = model.currentRoom(at: now)
        let heating = model.menuHeating(at: now)
        let status = model.menuStatus
        HStack(spacing: 6) {
            Text(reading.device.name).font(.headline).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            if reading.locked || model.changingLock {
                Image(systemName: "lock.fill").accessibilityLabel("Child lock")
            }
            if model.demo { Text("Preview").foregroundStyle(.secondary).font(.caption) }
            Spacer(minLength: 0)
            if let on = reading.on {
                Toggle("Heater power", isOn: Binding(get: { on }, set: { value in
                    if value { confirmID = reading.device.id }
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
            if heating {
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

    private func step(_ delta: Int, _ reading: Reading) -> some View {
        let unit = reading.fahrenheit && reading.nativeTarget != nil && model.fine ? "1°F" : "1°C"
        let description = (delta > 0 ? "Raise target by " : "Lower target by ") + unit
        return Button { model.adjust(by: delta, for: reading.device.id) } label: {
            Image(systemName: delta > 0 ? "plus" : "minus")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 26).contentShape(Rectangle())
        }.buttonStyle(.borderless).disabled(!model.canAdjust(by: delta))
            .accessibilityLabel(description).help(description)
    }

    @ViewBuilder private func confirmation(_ reading: Reading) -> some View {
        Divider()
        VStack(alignment: .leading, spacing: 4) {
            Text("Turn on \(reading.device.name)?").font(.headline)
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
        if let index = modes.firstIndex(where: { $0.id == r.modeID }), modes.count <= 5,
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
