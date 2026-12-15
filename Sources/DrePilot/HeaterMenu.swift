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
    @ObservedObject var model: Controller
    let openMain: () -> Void
    let openPreferences: () -> Void
    @State private var confirmID: String?
    @AccessibilityFocusState private var confirmationFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(model.selected?.name ?? "Heater controls", systemImage: "heater.vertical")
                    .font(.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if model.selected != nil {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }.buttonStyle(.borderless).disabled(model.inUse)
                        .help("Refresh heater (⌘R)").accessibilityLabel("Refresh heater")
                        .keyboardShortcut("r")
                }
                Button(action: openPreferences) {
                    Image(systemName: "gearshape").frame(width: 24, height: 24)
                }.buttonStyle(.borderless).help("Settings (⌘,)").accessibilityLabel("Settings")
                    .keyboardShortcut(",")
            }
            if let r = model.reading {
                details(r)
                if let end = model.localEnd ?? model.home?.offDate, end > Date() {
                    Label("Off at " + end.formatted(date: .omitted, time: .shortened), systemImage: "moon.stars")
                }
                if model.syncing && !model.changingPower {
                    Label("Syncing changes…", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(Color.copper)
                }
            } else {
                Note(model.menuStatus)
            }
            if let message = model.notice ?? model.warning ?? model.event {
                Text(message).font(.callout).foregroundStyle(Color.copper).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button(model.signInHint != nil && !model.signedIn ? "Sign In Again…" : "Open Window", action: openMain).buttonStyle(.borderless)
                    .fontWeight(.semibold)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.borderless)
                    .keyboardShortcut("q").help("Quit DrePilot (⌘Q)").accessibilityLabel("Quit DrePilot")
            }
        }
        .padding(18).frame(width: 310).fixedSize(horizontal: false, vertical: true)
        .onAppear { Task { await model.tick() } }
        .onDisappear { confirmID = nil }
        .onChange(of: model.selected?.id) { _, _ in confirmID = nil }
        .onChange(of: model.available(.power(true))) { _, enabled in if !enabled { confirmID = nil } }
    }

    @ViewBuilder private func details(_ r: Reading) -> some View {
        let room = model.currentRoom(at: Date())
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                if model.menuHeating(at: Date()) {
                    Image(systemName: "flame.fill").foregroundStyle(Color.copper).accessibilityHidden(true)
                }
                Text(model.menuStatus).font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                if r.locked || model.changingLock {
                    Image(systemName: "lock.fill").accessibilityLabel("Child lock")
                }
                Spacer(minLength: 0)
                if model.demo {
                    Text("Preview").font(.caption.weight(.semibold)).foregroundStyle(Color.copper)
                }
            }
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Room").foregroundStyle(.secondary).font(.callout)
                    Text(room ?? "—").font(.system(size: 28, weight: .medium, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                if let on = r.on, confirmID == nil, on || !model.changingPower {
                    Button {
                        if on { model.request(.power(false), for: r.device.id) }
                        else { confirmID = r.device.id }
                    } label: {
                        Label(on ? "Turn off" : "Turn on…", systemImage: "power")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 3)
                    }.secondaryAction().controlSize(.large).disabled(!model.available(.power(!on)))
                }
            }
            if r.on == true, !r.device.modes.isEmpty {
                Divider()
                modePicker(r, modes: r.device.modes)
            }
            if r.canSetTarget, !model.failedRead, r.online, let target = r.preciseTarget {
                HStack {
                    TargetStep(model: model, reading: r, delta: -1, diameter: 36)
                    Spacer()
                    VStack(spacing: 2) {
                        Text("Eco target").font(.callout).foregroundStyle(.secondary)
                        Text(degrees(target)).monospacedDigit().font(.system(size: 24, weight: .medium, design: .rounded))
                    }.accessibilityElement(children: .combine)
                    Spacer()
                    TargetStep(model: model, reading: r, delta: 1, diameter: 36)
                }
            } else if r.on == true, r.fanOnly, let home = model.home, home.hasFan, let speed = home.fan {
                HStack {
                    Text("Fan speed").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Picker("Fan speed", selection: Binding(get: { speed }, set: {
                        model.requestHome(.fan($0), for: r.device.id)
                    })) {
                        ForEach(1...3, id: \.self) { level in
                            Text("F\(level)").tag(level)
                        }
                    }.pickerStyle(.segmented).labelsHidden()
                        .disabled(!(1...3).contains { model.canSend(.fan($0)) })
                }
            }
        }.padding(15)
            .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
        if let id = confirmID, id == r.device.id, model.available(.power(true)) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Turn on \(r.device.name)?").font(.headline)
                Note(model.powerOnMessage)
            }
            .accessibilityElement(children: .combine)
            .accessibilityFocused($confirmationFocused)
            .onAppear { confirmationFocused = true }
            HStack {
                Button("Cancel", role: .cancel) { confirmID = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Turn on") {
                    confirmID = nil
                    model.request(.power(true), for: id)
                }.buttonStyle(.bordered)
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
        if current != nil && modes.count <= 5 && modes.allSatisfy({ $0.isFan || $0.name.count <= 4 }) {
            Picker("Mode", selection: selection) {
                ForEach(modes) { mode in
                    Text(mode.isFan ? "Fan" : mode.name)
                        .accessibilityLabel(mode.name).tag(mode.id)
                }
            }.pickerStyle(.segmented).labelsHidden().disabled(!enabled)
                .frame(maxWidth: .infinity)
        } else {
            Picker("Mode", selection: selection) {
                if current == nil { Text("Choose mode").tag("").disabled(true) }
                ForEach(modes) { mode in Text(mode.name).tag(mode.id) }
            }.pickerStyle(.menu).disabled(!enabled)
        }
    }
}
