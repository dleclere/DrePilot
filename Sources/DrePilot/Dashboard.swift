import SwiftUI
import ThermalCore

struct Dashboard: View {
    @ObservedObject var model: Controller
    @State private var confirmID: String?
    @State private var lockChange: Bool?
    @State private var confirmLeave = false
    @Environment(\.drePilotLayout) private var layout
    private var split: Bool {
        model.reading != nil && layout.splitHeader(preview: model.demo, multiple: model.devices.count > 1)
    }

    var body: some View {
        VStack(spacing: layout.short ? 9 : 14) {
            HStack(spacing: layout.tight ? 7 : 12) {
                Mark()
                if model.demo {
                    Text("Preview").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.copper)
                        .padding(.horizontal, 9).padding(.vertical, 5).background(Color(hex: 0xffe6d5), in: Capsule())
                }
                Spacer(minLength: 0)
                if !split && model.reading != nil {
                    navigation
                    Spacer(minLength: 0)
                }
                if model.devices.count > 1 {
                    Menu {
                        ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                            Button("\(index+1). \(device.name) · \(device.model)") { Task { await model.choose(device) } }
                        }
                    } label: {
                        if layout.tight { Image(systemName: "heater.vertical") }
                        else { Text(model.selected?.name ?? "Choose heater").lineLimit(1) }
                    }.frame(maxWidth: layout.tight ? 48 : 125).disabled(model.inUse)
                        .accessibilityLabel("Choose heater")
                }
                Button { Task { await model.refresh() } } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 24)
                }.buttonStyle(.plain).disabled(model.inUse || model.selected == nil)
                    .help("Refresh heater").accessibilityLabel("Refresh heater").keyboardShortcut("r")
                Button(model.demo ? "Exit preview" : "Sign out") {
                    if model.localEnd != nil { confirmLeave = true } else { model.leave() }
                }.disabled(model.busy || model.syncing).buttonStyle(.bordered).fixedSize()
            }
            if split { navigation }
            if let reading = model.reading {
                Group {
                    switch model.page {
                    case .controls: controllerPage(reading)
                    case .history: TemperatureHistory(model: model)
                    case .comfort: Comfort(model: model, reading: reading)
                    case .device: DeviceDetails(model: model, reading: reading)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).id(reading.device.id)
            } else {
                ScrollView {
                    VStack(spacing: 15) {
                        if model.inUse { ProgressView().controlSize(.large) }
                        else { Image(systemName: "heater.vertical").font(.system(size: 45)).foregroundStyle(Color.copper) }
                        Text(model.inUse ? "Checking Dreo Home…" : model.notice == nil ? "No paired heaters found" : "Can’t load your heater")
                            .font(.system(size: 22, weight: .semibold))
                        if !model.inUse {
                            Text("Pair your heater in Dreo Home and check that you’re using the same account.")
                                .foregroundStyle(Color.dim)
                            Button("Find heaters again") { Task { await model.discover() } }.controlSize(.large)
                        }
                    }.multilineTextAlignment(.center).padding(15).frame(maxWidth: .infinity)
                }.defaultScrollAnchor(.center).scrollBounceBehavior(.basedOnSize)
            }
            footer.frame(minHeight: layout.short ? 22 : 32, alignment: .center)
        }.frame(maxWidth: 1160)
        .padding(.horizontal, layout.margin)
        .padding(.vertical, layout.short ? 10 : layout.large ? 24 : 16)
        .alert(lockChange == true ? "Lock the heater controls?" : "Unlock the heater controls?",
               isPresented: Binding(get: { lockChange != nil }, set: { if !$0 { lockChange = nil } }),
               presenting: lockChange) { value in
            Button("Cancel", role: .cancel) {}
            if let id = model.selected?.id {
                Button(value ? "Lock" : "Unlock") { model.request(.toggle("childlock_switch", value), for: id) }
            }
        } message: { _ in Text("This changes the child lock on the heater. It won’t change its power or temperature.") }
        .alert("Cancel the Mac timer and sign out?", isPresented: $confirmLeave) {
            Button("Keep timer", role: .cancel) {}
            Button("Cancel timer and sign out", role: .destructive) { model.leave() }
        } message: { Text("The heater will keep its current settings.") }
        .alert("Turn on \(model.selected?.name ?? "this heater")?", isPresented: Binding(
            get: { confirmID != nil }, set: { if !$0 { confirmID = nil } }), presenting: confirmID) { id in
                Button("Cancel", role: .cancel) {}
                Button("Turn on") { model.request(.power(true), for: id) }
            } message: { _ in
                Text(model.powerOnMessage)
            }
    }

    private var navigation: some View {
        Picker("Page", selection: $model.page) {
            ForEach(Page.allCases, id: \.self) { page in
                Text(page.rawValue).tag(page)
            }
        }.pickerStyle(.segmented).labelsHidden().controlSize(layout.tight ? .regular : .large)
            .frame(maxWidth: split ? 470 : 390)
    }

    private func controllerPage(_ reading: Reading) -> some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let stack = layout.stacked
            let columns = stack ? AnyLayout(VStackLayout(spacing: 14)) :
                AnyLayout(HStackLayout(alignment: .top, spacing: layout.gap))
            ScrollView {
                columns {
                    if stack {
                        compactThermostat(reading)
                    } else {
                        thermostat(reading, height: height)
                            .frame(width: layout.dialColumn)
                    }
                    controls(reading)
                }
                .frame(maxWidth: .infinity, minHeight: stack ? nil : min(720, height), alignment: .top)
                .padding(.horizontal, 1)
            }.scrollBounceBehavior(.basedOnSize)
        }
    }

    private func powerButton(_ reading: Reading, compact: Bool = false) -> some View {
        let on = reading.on == true
        return Button {
            if on { model.request(.power(false), for: reading.device.id) }
            else { confirmID = reading.device.id }
        } label: {
            Label(on ? "Turn off" : "Turn on", systemImage: "power")
                .frame(width: compact ? 94 : 112)
        }.buttonStyle(SolidButton(color: compact ? .copper : on ? .ink : .copper)).fixedSize()
            .disabled(!model.available(.power(!on)))
    }

    private func compactThermostat(_ reading: Reading) -> some View {
        let showTarget = reading.canSetTarget
        let room = reading.room.map(degrees) ?? "—"
        let value = showTarget ? (reading.preciseTarget.map(degrees) ?? "—") : room
        let short = layout.short
        return VStack(spacing: short ? 9 : 14) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(reading.device.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 5) {
                        Circle().fill(reading.on == true && reading.online && !model.failedRead ? Color.ember : .white.opacity(0.4))
                            .frame(width: 6, height: 6)
                        Text(powerStatus(reading))
                        if reading.locked || model.changingLock {
                            Image(systemName: "lock.fill").foregroundStyle(Color.ember)
                                .accessibilityLabel("Child lock")
                        }
                    }.font(.system(size: 12)).foregroundStyle(.white.opacity(0.8))
                }
                Spacer()
                powerButton(reading, compact: true)
            }
            HStack(spacing: 12) {
                if showTarget { TargetStep(model: model, reading: reading, delta: -1) }
                VStack(spacing: 1) {
                    Text(showTarget ? "Eco target" : "Room temperature")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                    Text(value).font(.system(size: short ? 38 : 46, weight: .medium, design: .rounded))
                        .lineLimit(1).monospacedDigit().minimumScaleFactor(0.7).contentTransition(.numericText())
                }.frame(maxWidth: .infinity)
                if showTarget { TargetStep(model: model, reading: reading, delta: 1) }
            }
            HStack(spacing: 6) {
                if showTarget {
                    Label("Room  \(room)", systemImage: "thermometer.medium")
                } else { Text(reading.on == true ? reading.modeName : model.changingPower ? powerStatus(reading) : "Standby") }
                Spacer()
                if let end = model.localEnd ?? model.home?.offDate, end > Date() {
                    Button { model.page = .comfort } label: {
                        Label(end.formatted(date: .omitted, time: .shortened), systemImage: "timer")
                    }.buttonStyle(.plain).foregroundStyle(Color.ember)
                } else if showTarget, reading.fahrenheit, let n = reading.nativeTarget {
                    Text("\(n)°F")
                } else { Text(reading.device.model) }
            }.foregroundStyle(.white.opacity(0.85)).font(.system(size: 13, weight: .medium))
        }.foregroundStyle(.white).padding(.horizontal, layout.tight ? 16 : 22)
            .padding(.vertical, short ? 12 : 18).background(dialBackground(reading), in: RoundedRectangle(cornerRadius: 21))
    }

    private func dialBackground(_ reading: Reading) -> RadialGradient {
        let glow = model.glow && reading.on == true && reading.online && !model.failedRead
        return RadialGradient(colors: [Color(hex: glow ? 0x994620 : 0x443932), Color(hex: 0x252624)],
                              center: .topLeading, startRadius: 0, endRadius: 450)
    }

    private func powerStatus(_ reading: Reading) -> String {
        if !reading.online { return "Offline" }
        if model.failedRead { return "Stale" }
        if model.changingPower { return reading.on == true ? "Turning on…" : "Turning off…" }
        guard let on = reading.on else { return "Unknown" }
        return on ? "On" : "Off"
    }

    private func thermostat(_ reading: Reading, height: CGFloat) -> some View {
        let diameter = layout.dialDiameter(height: height)
        let isOn = reading.on == true
        let active = isOn && reading.online && !model.failedRead
        let room = reading.room.map { $0.formatted(.number.precision(.fractionLength(0...1))) + "°C" } ?? "—"
        let showTarget = reading.canSetTarget
        let label = showTarget ? "Eco target" : "Room temperature"
        let number = showTarget ? (reading.preciseTarget.map(degrees) ?? "—") : room
        let fine = reading.fahrenheit && reading.nativeTarget != nil && model.fine
        let limits = reading.limits ?? 5...35
        let position = ((reading.preciseTarget ?? reading.room ?? 0) - Double(limits.lowerBound)) / Double(limits.count - 1)
        return VStack(spacing: 0) {
            HStack {
                Image(systemName: "heater.vertical.fill").foregroundStyle(Color.ember)
                Text(reading.device.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                Spacer()
                Circle().fill(active ? Color.ember : Color.white.opacity(0.42)).frame(width: 7, height: 7)
                Text(powerStatus(reading))
                    .font(.system(size: 13, weight: .medium)).fixedSize()
            }.foregroundStyle(.white)
            if reading.locked || model.changingLock {
                Label(model.changingLock ? (reading.locked ? "Locking…" : "Unlocking…") : "Child lock on",
                      systemImage: reading.locked ? "lock.fill" : "lock.open").foregroundStyle(Color.ember).font(.caption).padding(.top, 8)
            }
            Spacer(minLength: 4)
            ZStack(alignment: .bottom) {
                Dial(value: number, caption: label, fraction: position, bright: active && showTarget, diameter: diameter)
                if showTarget {
                    HStack(spacing: diameter < 210 ? 12 : 24) {
                        TargetStep(model: model, reading: reading, delta: -1)
                        TargetStep(model: model, reading: reading, delta: 1)
                    }.padding(.bottom, 2)
                } else {
                    Text(isOn ? reading.modeName : model.changingPower ? "Awaiting power off" : "Standby").font(.headline).foregroundStyle(.white.opacity(0.85)).padding(.bottom, 24)
                }
            }
            if showTarget, let n = reading.nativeTarget, reading.fahrenheit {
                Text("\(n)°F  ·  \(fine ? "1°F steps" : "Whole °C steps")").foregroundStyle(.white.opacity(0.78)).padding(.top, 6)
            }
            Spacer(minLength: 4)
            Divider().overlay(.white.opacity(0.2)).padding(.bottom, 14)
            HStack(spacing: 7) {
                Image(systemName: showTarget ? "thermometer.medium" : "wave.3.right")
                Text(showTarget ? "Room" : "Model")
                Spacer()
                Text(showTarget ? room : reading.device.model).fontWeight(.semibold)
            }.font(.system(size: 14)).foregroundStyle(.white.opacity(0.9))
            if let end = model.localEnd ?? model.home?.offDate, end > Date() {
                Button { model.page = .comfort } label: {
                    Label((model.changingTimer ? "Setting timer for " : "Off at ") + end.formatted(date: .omitted, time: .shortened), systemImage: "timer")
                }.buttonStyle(.plain).foregroundStyle(Color.ember).padding(.top, 8)
            }
        }.padding(layout.short ? 16 : 22).frame(maxWidth: .infinity, minHeight: min(720, height)).fixedSize(horizontal: false, vertical: true)
            .background(dialBackground(reading), in: RoundedRectangle(cornerRadius: 24))
    }

    private var stepPicker: some View {
        Picker("Adjustment", selection: $model.fine) {
            Text("Fine · 1°F").tag(true)
            Text("Whole °C").tag(false)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
    }

    private func controls(_ r: Reading) -> some View {
        let chooseStep = r.canSetTarget && r.fahrenheit && r.nativeTarget != nil
        let inlineStep = layout.short && !layout.stacked
        let modes = r.device.modes
        let isOn = r.on == true
        return VStack(alignment: .leading, spacing: layout.large ? 23 : layout.short ? 11 : 16) {
            if !layout.stacked {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(r.device.isAtom ? "Atom 316S" : "Dreo heater").font(.system(size: layout.large ? 25 : 21, weight: .semibold))
                        Text(r.device.model).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.dim)
                    }
                    Spacer()
                    powerButton(r)
                }
                Divider()
            }
            VStack(alignment: .leading, spacing: layout.short ? 7 : 10) {
                HStack {
                    Text("Mode").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    if inlineStep && chooseStep { stepPicker }
                }
                if modes.isEmpty {
                    Text("Dreo hasn’t supplied mode controls for this heater.").foregroundStyle(Color.dim)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: min(5, modes.count)), spacing: 7) {
                        ForEach(modes) { mode in
                            let selected = isOn && r.modeID == mode.id
                            let enabled = model.available(.mode(mode.id))
                            Button { model.request(.mode(mode.id), for: r.device.id) } label: {
                                VStack(spacing: 7) {
                                    Image(systemName: mode.isEco ? "leaf" : mode.isFan ? "fan" : "heat.waves")
                                        .font(.system(size: 18, weight: .medium))
                                    Text(mode.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                }.frame(maxWidth: .infinity, minHeight: layout.short ? 56 : layout.large ? 89 : 68)
                                    .foregroundStyle(selected ? Color.copper : Color.ink)
                                    .background(selected ? Color(hex: 0xffe9da) : .white, in: RoundedRectangle(cornerRadius: 13))
                                    .overlay(RoundedRectangle(cornerRadius: 13).stroke(selected ? Color.copper : .line, lineWidth: 1))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).disabled(!enabled && !selected)
                                .opacity(selected || enabled || model.inUse ? 1 : 0.85)
                                .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                Text(modeDetail(r)).font(.system(size: 12.5)).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            }
            if r.fanOnly && isOn {
                HStack {
                    Text("Fan speed").fontWeight(.medium)
                    Spacer()
                    if model.home?.hasFan == true {
                        ForEach(1...3, id: \.self) { speed in
                            let selected = model.home?.fan == speed
                            Button("F\(speed)") { model.requestHome(.fan(speed), for: r.device.id) }
                                .buttonStyle(.borderedProminent).tint(selected ? Color.copper : Color.dim)
                                .disabled(!selected && !model.canSend(.fan(speed)))
                        }
                    } else if model.linked {
                        Text("Unavailable").foregroundStyle(Color.dim)
                    } else { Button("Connect Dreo Home") { model.page = .device }.buttonStyle(.link) }
                }
            } else if !inlineStep && chooseStep {
                HStack {
                    Text(layout.tight ? "Steps" : "Adjustment").fontWeight(.medium)
                    Spacer()
                    stepPicker
                }
            }
            if !r.extras.isEmpty {
                Divider()
                VStack(spacing: layout.large ? 20 : layout.short ? 8 : 12) {
                    ForEach(r.extras) { option in
                        Toggle(isOn: Binding(get: { option.value }, set: { value in
                            if option.id == "childlock_switch" { lockChange = value }
                            else { model.request(.toggle(option.id, value), for: r.device.id) }
                        })) {
                            Label(option.name, systemImage: option.icon).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }.toggleStyle(.switch).controlSize(.small).font(.system(size: 14))
                            .disabled(!model.available(.toggle(option.id, !option.value)))
                    }
                }.padding(.horizontal, 2)
            }
        }.padding(.vertical, layout.stacked || layout.short ? 2 : 8).frame(maxWidth: .infinity, alignment: .top)
    }

    private func modeDetail(_ r: Reading) -> String {
        if !r.online { return "Dreo has no live connection. Last reported values are shown." }
        if model.changingPower { return "Waiting for the heater to confirm power. Check the heater if this takes longer than expected." }
        if model.changingLock { return "Waiting for the heater to confirm child lock." }
        if r.on == nil { return "Power status is unavailable. Refresh or check Dreo Home." }
        if r.locked { return r.on == true ? "Child lock is on. You can still request power off." : "Child lock is on. Unlock to change settings." }
        if r.on == false { return "Turn on the heater to change its mode." }
        if r.eco {
            if let range = r.nativeLimits, r.fahrenheit && model.fine {
                return "Eco holds the target. Each 1°F step is about 0.56°C (\(range.lowerBound)–\(range.upperBound)°F)."
            }
            if let range = r.limits { return "Eco maintains your target temperature (\(range.lowerBound)–\(range.upperBound)°C)." }
            return "Dreo hasn’t reported a usable temperature range."
        }
        if r.device.modes.contains(where: { $0.id == r.modeID && $0.isFan }) { return "Fan only circulates air without heating." }
        return "Heat levels use fixed power. Choose Eco to set a temperature."
    }

    private var footer: some View {
        HStack(spacing: 9) {
            if let issue = model.notice ?? model.warning {
                Image(systemName: "exclamationmark.circle").foregroundStyle(Color.copper)
                Text(issue).foregroundStyle(Color.copper).fixedSize(horizontal: false, vertical: true)
            } else if let event = model.event {
                Image(systemName: "bell").foregroundStyle(Color.copper)
                Text(event).foregroundStyle(Color.copper)
                Button("Dismiss") { model.event = nil }.buttonStyle(.link)
            } else if model.demo {
                Image(systemName: "desktopcomputer")
                Text(layout.tight ? "Simulated heater" : "Simulated heater. Changes stay on this Mac.")
            } else if let r = model.reading {
                Image(systemName: "cloud")
                Text("Dreo \(model.region)  ·  \(layout.tight ? "" : "Last read ")\(r.time.formatted(date: .omitted, time: .standard))")
            }
            Spacer()
            if model.inUse {
                ProgressView().controlSize(.small)
                Text(model.syncing ? "Syncing…" : "Reading…")
                    .foregroundStyle(model.syncing ? Color.copper : Color.dim)
                    .help(model.syncing ? "Showing your choices while Dreo confirms them." : "Updating from Dreo.")
            } else if !model.demo && model.selected != nil {
                Button("Find heaters") { Task { await model.discover() } }.buttonStyle(.link).fixedSize()
            }
        }.font(.system(size: 12.5)).foregroundStyle(Color.dim)
    }
}

/// Both windows use the same limits, click handling and step size.
struct TargetStep: View {
    @ObservedObject var model: Controller
    let reading: Reading
    let delta: Int
    var diameter: CGFloat = 44

    var body: some View {
        let fine = reading.fahrenheit && reading.nativeTarget != nil && model.fine
        let enabled = model.canAdjust(by: delta)
        let description = (delta > 0 ? "Raise target by " : "Lower target by ") + (fine ? "1°F" : "1°C")
        Button { model.adjust(by: delta, for: reading.device.id) } label: {
            Image(systemName: delta > 0 ? "plus" : "minus").font(.system(size: diameter < 44 ? 16 : 18, weight: .medium))
                .frame(width: diameter, height: diameter).foregroundStyle(.white)
                .background(.white.opacity(0.14), in: Circle()).contentShape(Circle())
        }.buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.38)
            .accessibilityLabel(description).help(description)
    }
}
