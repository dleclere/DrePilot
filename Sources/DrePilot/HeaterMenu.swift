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

    var menuStatus: String {
        if !signedIn {
            if restoring { return "Restoring your session…" }
            return busy ? "Signing in…" : "Sign in to DrePilot to see your heater."
        }
        if failedRead { return "Reading unavailable" }
        guard let r = reading else { return inUse ? "Finding your heater…" : "No heater selected" }
        if !r.online { return "Offline" }
        if Date().timeIntervalSince(r.time) > 45 { return "Reading out of date" }
        if changingPower { return r.on == true ? "Turning on…" : "Turning off…" }
        guard let on = r.on else { return "Power unknown" }
        if on && menuHeating(at: Date()) { return "\(r.modeName) · Heating" }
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
    @State private var confirmID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Mark()
                Spacer()
                if model.demo {
                    Text("Preview").font(.caption.weight(.semibold)).foregroundStyle(Color.copper)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Color(hex: 0xffe6d5), in: Capsule())
                }
                if model.selected != nil {
                    Button {
                        Task { await model.refresh() }
                    } label: {
                        Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                    }.buttonStyle(.plain).disabled(model.inUse)
                        .help("Refresh heater").accessibilityLabel("Refresh heater")
                }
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
                Button("Open DrePilot", action: openMain).buttonStyle(.plain)
                    .fontWeight(.semibold).foregroundStyle(Color.copper)
                Spacer()
                Button("Quit DrePilot") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(Color.dim)
            }
        }
        .padding(18).frame(width: 310).fixedSize(horizontal: false, vertical: true)
        .background(Color.paper).foregroundStyle(Color.ink).tint(.copper)
        .environment(\.colorScheme, .light)
        .onAppear { Task { await model.tick() } }
        .onDisappear { confirmID = nil }
        .onChange(of: model.selected?.id) { _, _ in confirmID = nil }
        .onChange(of: model.available(.power(true))) { _, enabled in if !enabled { confirmID = nil } }
    }

    @ViewBuilder private func details(_ r: Reading) -> some View {
        let room = model.currentRoom(at: Date())
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(r.device.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    .help(r.device.name)
                Spacer(minLength: 3)
                if r.locked || model.changingLock {
                    Image(systemName: "lock.fill").accessibilityLabel("Child lock")
                }
                Text(model.menuStatus).font(.callout.weight(.medium)).foregroundStyle(Color.ember)
                    .lineLimit(1).layoutPriority(1)
            }
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Room").foregroundStyle(.white.opacity(0.76)).font(.callout)
                    Text(room ?? "—").font(.system(size: 28, weight: .medium, design: .rounded))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
                if let on = r.on, confirmID == nil, on || !model.changingPower {
                    Button {
                        if on { model.request(.power(false), for: r.device.id) }
                        else { confirmID = r.device.id }
                    } label: {
                        Label(on ? "Turn off" : "Turn on…", systemImage: "power")
                            .font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 12).frame(height: 34)
                            .background(.white.opacity(0.14), in: Capsule()).contentShape(Capsule())
                    }.buttonStyle(.plain).disabled(!model.available(.power(!on)))
                }
            }
            if r.canSetTarget, !model.failedRead, r.online, let target = r.preciseTarget {
                Divider().overlay(.white.opacity(0.2))
                HStack {
                    TargetStep(model: model, reading: r, delta: -1, diameter: 36)
                    Spacer()
                    VStack(spacing: 2) {
                        Text("Eco target").font(.callout).foregroundStyle(.white.opacity(0.76))
                        Text(degrees(target)).monospacedDigit().font(.system(size: 24, weight: .medium, design: .rounded))
                    }
                    Spacer()
                    TargetStep(model: model, reading: r, delta: 1, diameter: 36)
                }
            }
        }.padding(15).foregroundStyle(.white)
            .background(Color.ink, in: RoundedRectangle(cornerRadius: 16))
        if let id = confirmID, id == r.device.id, model.available(.power(true)) {
            Note(model.powerOnMessage)
            HStack {
                Button("Cancel", role: .cancel) { confirmID = nil }
                Spacer()
                Button("Turn on") {
                    confirmID = nil
                    model.request(.power(true), for: id)
                }.buttonStyle(.borderedProminent)
            }
        }
    }
}
