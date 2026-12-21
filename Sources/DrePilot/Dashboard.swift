import SwiftUI
import ThermalCore

struct Dashboard: View {
    @ObservedObject var model: Controller
    @State private var confirmID: String?
    @State private var lockChange: Bool?
    @Environment(\.drePilotLayout) private var layout
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: layout.short ? 9 : 14) {
            if let reading = model.reading {
                Group {
                    switch model.page {
                    case .controls: controllerPage(reading)
                    case .history:
                        if reading.device.isFan && reading.room == nil && model.samples.isEmpty {
                            ContentUnavailableView("No temperature history", systemImage: "thermometer.medium",
                                description: Text("This fan hasn’t reported a room temperature. DrePilot records readings when a device supplies both temperature and units."))
                        } else { TemperatureHistory(model: model) }
                    case .comfort: Comfort(model: model, reading: reading)
                    case .device: DeviceDetails(model: model, reading: reading)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).id(reading.device.id)
            } else {
                ScrollView {
                    VStack(spacing: 15) {
                        if model.inUse { ProgressView().controlSize(.large) }
                        else { Image(systemName: "fan").font(.system(size: 45)).foregroundStyle(Color.copper) }
                        Text(model.inUse ? "Finding Dreo devices…" : model.notice == nil ? "No paired heaters or fans found" : "Can’t load your devices")
                            .font(.system(size: 22, weight: .semibold))
                        if !model.inUse {
                            Text(model.failedRead ? "DrePilot will try again automatically." :
                                "Pair your heater or fan in Dreo Home and check that you’re using the same account.")
                                .foregroundStyle(Color.dim)
                            Button("Find devices again") { Task { await model.discover() } }.controlSize(.large)
                        }
                    }.multilineTextAlignment(.center).padding(15).frame(maxWidth: .infinity)
                }.defaultScrollAnchor(.center).scrollBounceBehavior(.basedOnSize)
            }
            footer.frame(minHeight: layout.short ? 22 : 32, alignment: .center)
        }.frame(maxWidth: 1160)
        .padding(.horizontal, layout.margin)
        .padding(.vertical, layout.short ? 10 : layout.large ? 24 : 16)
        .onChange(of: model.selected?.id) { _, _ in lockChange = nil; confirmID = nil }
        .alert(lockChange == true ? "Lock the controls?" : "Unlock the controls?",
               isPresented: Binding(get: { lockChange != nil }, set: { if !$0 { lockChange = nil } }),
               presenting: lockChange) { value in
            Button("Cancel", role: .cancel) {}
            if let id = model.selected?.id {
                Button(value ? "Lock" : "Unlock") { model.request(.toggle("childlock_switch", value), for: id) }
            }
        } message: { _ in Text("This changes the child lock on the selected device.") }
        .alert("Turn on \(model.selected.map(model.heaterName) ?? "this device")?", isPresented: Binding(
            get: { confirmID != nil }, set: { if !$0 { confirmID = nil } }), presenting: confirmID) { id in
                Button("Cancel", role: .cancel) {}
                Button("Turn on") { model.request(.power(true), for: id) }
            } message: { _ in
                Text(model.powerOnMessage)
            }
    }

    private func controllerPage(_ reading: Reading) -> some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            let stack = layout.stacked
            let columns = stack ? AnyLayout(VStackLayout(spacing: 14)) :
                AnyLayout(HStackLayout(alignment: .top, spacing: layout.gap))
            ScrollView {
                columns {
                    if reading.device.isFan {
                        fanOverview(reading, height: height)
                            .frame(width: stack ? nil : layout.dialColumn)
                    } else if stack {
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

    private func fanOverview(_ reading: Reading, height: CGFloat) -> some View {
        let current = model.currentReading(at: Date()) != nil
        let active = current && reading.on == true
        let showSpeed = reading.on == true && reading.fanSpeed != nil
        let dial = !layout.stacked && height >= 390
        let diameter = min(220, max(132, height - 260), layout.dialColumn - 74)
        let speedRange = reading.fanSpeedRange.flatMap { range in
            showSpeed && range.count > 1 && range.contains(reading.fanSpeed ?? 0) ? range : nil
        }
        return VStack(spacing: layout.short ? 12 : 18) {
            HStack(spacing: 8) {
                Text(model.heaterName(reading.device))
                    .font(.system(size: 16, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                if reading.locked || model.changingLock {
                    Image(systemName: "lock.fill").foregroundStyle(Color.copper)
                        .accessibilityLabel("Child lock")
                }
                Spacer(minLength: 4)
                powerIndicator.font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    .fixedSize()
            }
            if dial { Spacer(minLength: 0) }
            VStack(spacing: dial ? 22 : 6) {
                ZStack {
                    if dial, let range = speedRange, let speed = reading.fanSpeed {
                        FanGauge(level: speed, range: range, active: active)
                            .frame(width: diameter, height: diameter)
                    }
                    VStack(spacing: 3) {
                        if showSpeed, let speed = reading.fanSpeed {
                            Text(speed.formatted())
                                .font(.system(size: layout.short ? 38 : 56, weight: .medium, design: .rounded))
                                .monospacedDigit().contentTransition(.numericText())
                            Label(current ? "Fan speed" : "Last fan speed", systemImage: "fan")
                                .font(.callout).foregroundStyle(.secondary)
                        } else {
                            Image(systemName: active ? "fan.fill" : "fan")
                                .font(.system(size: dial ? 88 : 46, weight: .medium))
                                .foregroundStyle(active ? Color.blue : Color.dim)
                                .accessibilityHidden(true)
                            if active { Text("Speed unavailable").font(.callout).foregroundStyle(.secondary) }
                        }
                    }.accessibilityElement(children: .combine)
                }
                if let range = speedRange, let speed = reading.fanSpeed {
                    HStack(spacing: 12) {
                        FanSpeedStep(model: model, deviceID: reading.device.id, delta: -1, diameter: layout.short ? 32 : 40)
                        Slider(value: Binding(get: { Double(speed) }, set: { value in
                            model.request(.fanSpeed(Int(value.rounded())), for: reading.device.id)
                        }), in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                            .tint(.blue).disabled(!current || !reading.canSetFanSpeed)
                            .accessibilityLabel("Fan speed")
                            .accessibilityValue("Speed \(speed) of \(range.upperBound)")
                        FanSpeedStep(model: model, deviceID: reading.device.id, delta: 1, diameter: layout.short ? 32 : 40)
                    }.frame(maxWidth: 380)
                }
            }.frame(maxWidth: .infinity)
            if dial { Spacer(minLength: 0) }
            Divider()
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(reading.device.model, systemImage: "fan")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary).lineLimit(1)
                    if let room = model.currentRoom(at: Date()) {
                        Label("Room \(room)", systemImage: "thermometer.medium")
                            .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let summary = model.timerSummary(at: Date()) {
                        Button { model.page = .comfort } label: {
                            Label(summary, systemImage: "timer").font(.callout)
                        }.buttonStyle(.plain).foregroundStyle(Color.copper).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                powerButton(reading, compact: true)
            }
        }.padding(layout.short ? 16 : 22)
            .frame(minHeight: dial ? min(height, 600) : nil)
            .background(
                RadialGradient(colors: [Color.blue.opacity(active ? 0.15 : 0.05), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 310),
                in: RoundedRectangle(cornerRadius: 21)
            ).contentPanel(radius: 21)
    }

    private func powerButton(_ reading: Reading, compact: Bool = false) -> some View {
        let on = reading.on == true
        let button = Button {
            if on { model.request(.power(false), for: reading.device.id) }
            else { confirmID = reading.device.id }
        } label: {
            Label(on ? "Turn off" : "Turn on", systemImage: "power")
                .foregroundStyle(Color.primary).frame(width: compact ? 83 : 96)
        }.controlSize(.large).fixedSize().disabled(!model.available(.power(!on)))
        return Group {
            if reading.device.isFan { button.buttonStyle(.bordered).buttonBorderShape(.capsule) }
            else { button.secondaryAction() }
        }
    }

    private func compactThermostat(_ reading: Reading) -> some View {
        let showTarget = reading.canSetTarget
        let room = reading.room.map(degrees) ?? "—"
        let value = showTarget ? (reading.preciseTarget.map(degrees) ?? "—") : room
        let short = layout.short
        return VStack(spacing: short ? 9 : 14) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.heaterName(reading.device)).font(.system(size: 16, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    HStack(spacing: 5) {
                        powerIndicator
                        if reading.locked || model.changingLock {
                            Image(systemName: "lock.fill").foregroundStyle(Color.copper)
                                .accessibilityLabel("Child lock")
                        }
                    }.font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                powerButton(reading, compact: true)
            }
            HStack(spacing: 12) {
                if showTarget { TargetStep(model: model, reading: reading, delta: -1) }
                VStack(spacing: 1) {
                    Text(dialLabel(showTarget))
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    Text(value).font(.system(size: short ? 38 : 46, weight: .medium, design: .rounded))
                        .lineLimit(1).monospacedDigit().minimumScaleFactor(0.7).contentTransition(.numericText())
                }.frame(maxWidth: .infinity)
                if showTarget { TargetStep(model: model, reading: reading, delta: 1) }
            }
            HStack(spacing: 6) {
                if showTarget {
                    let caption = model.currentReading(at: Date()) == nil ? "Last room" : "Room"
                    Label("\(caption)  \(room)", systemImage: "thermometer.medium")
                } else if reading.on == true {
                    Text(reading.modeName)
                } else if model.timerSummary(at: Date()) == nil {
                    Text("Model")
                }
                Spacer()
                if let summary = model.timerSummary(at: Date()) {
                    Button { model.page = .comfort } label: {
                        Label(summary, systemImage: "timer")
                    }.buttonStyle(.plain).foregroundStyle(Color.copper)
                } else if showTarget, reading.fahrenheit, let n = reading.nativeTarget {
                    Text("\(n)°F")
                } else { Text(reading.device.model) }
            }.foregroundStyle(.secondary).font(.system(size: 13, weight: .medium))
        }.padding(.horizontal, layout.tight ? 16 : 22)
            .padding(.vertical, short ? 12 : 18).background(dialBackground(reading), in: RoundedRectangle(cornerRadius: 21))
            .contentPanel(radius: 21)
    }

    private func dialLabel(_ target: Bool) -> String {
        if model.currentReading(at: Date()) == nil { return target ? "Last Eco target" : "Last room reading" }
        return target ? "Eco target" : "Room temperature"
    }

    private func dialBackground(_ reading: Reading) -> RadialGradient {
        let glow = model.glow && reading.on == true && model.currentReading(at: Date()) != nil
        let strength: Double = glow ? 0.36 : 0.085
        let warmth = scheme == .dark ? Color(hex: 0xff792e) : Color(hex: 0xff9138)
        return RadialGradient(colors: [warmth.opacity(strength), warmth.opacity(strength * 0.3), .clear],
                              center: .topLeading, startRadius: 0, endRadius: 500)
    }

    private var powerIndicator: some View {
        let now = Date()
        let heating = !model.changingPower && model.menuHeating(at: now)
        return HStack(spacing: 5) {
            if heating {
                Image(systemName: "flame.fill").foregroundStyle(.orange).accessibilityHidden(true)
            } else {
                Circle().fill(.secondary).frame(width: 6, height: 6).accessibilityHidden(true)
            }
            Text(model.powerStatus(at: now))
        }.accessibilityElement(children: .combine)
    }

    private func thermostat(_ reading: Reading, height: CGFloat) -> some View {
        let diameter = layout.dialDiameter(height: height)
        let isOn = reading.on == true
        let active = isOn && model.currentReading(at: Date()) != nil
        let room = reading.room.map { $0.formatted(.number.precision(.fractionLength(0...1))) + "°C" } ?? "—"
        let showTarget = reading.canSetTarget
        let label = dialLabel(showTarget)
        let number = showTarget ? (reading.preciseTarget.map(degrees) ?? "—") : room
        let fine = reading.fahrenheit && reading.nativeTarget != nil && model.fine
        let limits = reading.limits ?? 5...35
        let position = ((reading.preciseTarget ?? reading.room ?? 0) - Double(limits.lowerBound)) / Double(limits.count - 1)
        return VStack(spacing: 0) {
            HStack {
                Image(systemName: "heater.vertical.fill").foregroundStyle(Color.copper)
                Text(model.heaterName(reading.device)).font(.system(size: 16, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Spacer()
                powerIndicator
                    .font(.system(size: 13, weight: .medium)).fixedSize()
            }
            if reading.locked || model.changingLock {
                Label(model.changingLock ? (reading.locked ? "Locking…" : "Unlocking…") : "Child lock on",
                      systemImage: reading.locked ? "lock.fill" : "lock.open").foregroundStyle(Color.copper).font(.caption).padding(.top, 8)
            }
            Spacer(minLength: 4)
            ZStack(alignment: .bottom) {
                Dial(value: number, caption: label, fraction: position, bright: active && showTarget, diameter: diameter)
                if showTarget {
                    TemperatureButtons {
                        HStack(spacing: diameter < 210 ? 14 : 22) {
                            TargetStep(model: model, reading: reading, delta: -1)
                            TargetStep(model: model, reading: reading, delta: 1)
                        }
                    }.padding(.bottom, 2)
                } else if isOn {
                    Text(reading.modeName).font(.headline).foregroundStyle(.secondary).padding(.bottom, 24)
                }
            }
            if showTarget, let n = reading.nativeTarget, reading.fahrenheit {
                Text("\(n)°F  ·  \(fine ? "1°F steps" : "Whole °C steps")").foregroundStyle(.secondary).padding(.top, 6)
            }
            Spacer(minLength: 4)
            Divider().padding(.bottom, 14)
            HStack(spacing: 7) {
                Image(systemName: showTarget ? "thermometer.medium" : "wave.3.right")
                Text(showTarget ? (active ? "Room" : "Last room") : "Model")
                Spacer()
                Text(showTarget ? room : reading.device.model).fontWeight(.semibold)
            }.font(.body).foregroundStyle(.primary)
            if let summary = model.timerSummary(at: Date()) {
                Button { model.page = .comfort } label: {
                    Label(summary, systemImage: "timer")
                }.buttonStyle(.plain).foregroundStyle(Color.copper).padding(.top, 8)
            }
        }.padding(layout.short ? 16 : 22).frame(maxWidth: .infinity, minHeight: min(720, height)).fixedSize(horizontal: false, vertical: true)
            .background(dialBackground(reading), in: RoundedRectangle(cornerRadius: 24))
            .contentPanel(radius: 24)
    }

    private var stepPicker: some View {
        Picker("Adjustment", selection: $model.fine) {
            Text("Fine · 1°F").tag(true)
            Text("Whole °C").tag(false)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
    }

    private func controls(_ r: Reading) -> some View {
        let standaloneFan = r.device.isFan
        let chooseStep = !standaloneFan && r.canSetTarget && r.fahrenheit && r.nativeTarget != nil
        let inlineStep = layout.short && !layout.stacked
        let isOn = r.on == true
        return VStack(alignment: .leading, spacing: layout.large ? 23 : layout.short ? 11 : 16) {
            if !standaloneFan && !layout.stacked {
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
            modeControls(r, inlineSteps: inlineStep && chooseStep)
            if !standaloneFan && r.fanOnly && isOn {
                if r.fanSpeedRange != nil {
                    NativeFanSpeedRow(model: model, reading: r)
                } else if model.currentHome(at: Date()) != nil, model.home?.hasFan == true, let speed = model.home?.fan {
                    FanSpeedPicker(model: model, deviceID: r.device.id, speed: speed)
                } else {
                    HStack {
                        Text("Fan speed").fontWeight(.medium)
                        Spacer()
                        if model.linked { Text("Unavailable").foregroundStyle(Color.dim) }
                        else if r.device.isAtom { Button("Connect Dreo Home") { model.page = .device }.buttonStyle(.link) }
                        else { Text("Unsupported").foregroundStyle(Color.dim) }
                    }
                }
            } else if !inlineStep && chooseStep {
                HStack {
                    Text(layout.tight ? "Steps" : "Adjustment").fontWeight(.medium)
                    Spacer()
                    stepPicker
                }
            }
            if !r.extras.isEmpty || !r.swingOptions.isEmpty {
                VStack(spacing: layout.large ? 20 : layout.short ? 8 : 14) {
                    ForEach(r.extras) { option in
                        Toggle(isOn: Binding(get: { option.value }, set: { value in
                            if option.id == "childlock_switch" { lockChange = value }
                            else { model.request(.toggle(option.id, value), for: r.device.id) }
                        })) {
                            Label(option.name, systemImage: option.icon).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }.toggleStyle(.switch).controlSize(.regular).font(.body)
                            .disabled(!model.available(.toggle(option.id, !option.value)))
                    }
                    if !r.swingOptions.isEmpty {
                        SwingModePicker(model: model, reading: r)
                    }
                }.padding(.horizontal, 15).padding(.vertical, layout.short ? 10 : 15).contentPanel()
            }
        }.padding(.vertical, layout.stacked || layout.short ? 2 : 8).frame(maxWidth: .infinity, alignment: .top)
    }

    private func modeControls(_ r: Reading, inlineSteps: Bool) -> some View {
        let modes = r.device.modes
        let standaloneFan = r.device.isFan
        return VStack(alignment: .leading, spacing: layout.short ? 7 : 10) {
            if !standaloneFan || !modes.isEmpty {
                HStack {
                    Text("Mode").font(.headline)
                    Spacer()
                    if inlineSteps { stepPicker }
                }
                if modes.isEmpty {
                    Text("Dreo hasn’t supplied mode controls for this heater.").foregroundStyle(Color.dim)
                } else {
                    let capacity = standaloneFan ? (layout.tight && modes.contains { $0.name.count > 8 } ? 2 : 4) : 5
                    let rows = (modes.count + capacity - 1) / capacity
                    let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: (modes.count + rows - 1) / rows)
                    LazyVGrid(columns: columns, spacing: 7) {
                        ForEach(modes) { mode in modeButton(mode, reading: r) }
                    }
                }
            }
            if let detail = modeDetail(r) {
                Text(detail).font(.system(size: 12.5)).foregroundStyle(Color.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func modeButton(_ mode: Mode, reading: Reading) -> some View {
        let standaloneFan = reading.device.isFan
        let selected = reading.on == true && reading.modeID == mode.id
        let enabled = model.available(.mode(mode.id))
        let symbol = standaloneFan ? mode.fanSymbol : mode.isEco ? "leaf" : mode.isFan ? "fan" : "heat.waves"
        let title = standaloneFan ? mode.name : mode.spokenName
        return Button { model.request(.mode(mode.id), for: reading.device.id) } label: {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 18, weight: .medium))
                Text(mode.name).font(.system(size: 12, weight: .semibold))
                    .multilineTextAlignment(.center).lineLimit(standaloneFan ? 2 : 1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity, minHeight: layout.short ? 56 : layout.large ? 89 : 68)
                .contentShape(Rectangle())
        }.buttonStyle(ModeStyle(selected: selected, accent: standaloneFan ? (scheme == .dark ? .cyan : Color(nsColor: .systemBlue)) : .copper))
            .disabled(!enabled && (!selected || reading.locked || model.currentReading(at: Date()) == nil))
            .accessibilityLabel(title).accessibilityAddTraits(selected ? .isSelected : [])
            .help(title)
    }

    private func modeDetail(_ r: Reading) -> String? {
        let kind = r.device.isFan ? "fan" : "heater"
        if !r.online { return "Dreo has no live connection. Last reported values are shown." }
        if model.currentReading(at: Date()) == nil {
            return "Showing the last reading. Refresh with ⌘R to check the \(kind)."
        }
        if model.changingPower { return "Waiting for the \(kind) to confirm power. Check the \(kind) if this takes longer than expected." }
        if model.changingLock { return "Waiting for the \(kind) to confirm child lock." }
        if r.on == nil { return "Power status is unavailable. Refresh or check Dreo Home." }
        if r.locked { return r.on == true ? "Child lock is on. You can still request power off." : "Child lock is on. Unlock to change settings." }
        if r.on == false && (!r.device.isFan || !r.device.modes.isEmpty) { return "Turn on the \(kind) to change its mode." }
        if r.device.isFan { return nil }
        if r.eco {
            if let range = r.nativeLimits, r.fahrenheit && model.fine {
                return "Eco holds the target. Each 1°F step is about 0.56°C (\(range.lowerBound)–\(range.upperBound)°F)."
            }
            if let range = r.limits { return "Eco maintains your target temperature (\(range.lowerBound)–\(range.upperBound)°C)." }
            return "Dreo hasn’t reported a usable temperature range."
        }
        if r.device.modes.contains(where: { $0.id == r.modeID && $0.isFan }) { return "Fan only circulates air without heating." }
        return r.device.modes.contains(where: \.isEco)
            ? "Heat levels use fixed power. Choose Eco to set a temperature." : nil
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
                Text(layout.tight ? "Offline preview" : "Offline preview. Changes stay on this Mac.")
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
            } else if model.demo {
                if model.devices.count > 1 {
                    HeaterChooser(model: model, compact: false).help("Choose a simulated device")
                }
                Button("Exit Preview") { model.leave() }.fixedSize().disabled(model.syncing)
            } else if model.devices.count > 1 {
                HeaterChooser(model: model, compact: false)
                    .help("Choose a device or look for newly paired devices")
            } else if !model.demo && model.selected != nil {
                Button("Find devices") { Task { await model.discover() } }.buttonStyle(.link).fixedSize()
            }
        }.font(.system(size: 12.5)).foregroundStyle(Color.dim)
    }
}

private struct ModeStyle: ButtonStyle {
    let selected: Bool
    let accent: Color
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let highlight = configuration.isPressed ? 0.18 : hovered && enabled ? 0.09 : 0.0
        configuration.label
            .foregroundStyle(selected ? accent : Color.primary)
            .background(selected ? accent.opacity(0.12) : Color.clear, in: shape)
            .background(Color.primary.opacity(highlight), in: shape)
            .background(Color.panel, in: shape)
            .overlay(shape.strokeBorder(selected ? accent : Color.line, lineWidth: selected ? 1.5 : 0.75))
            .overlay(alignment: .topTrailing) {
                if selected && differentiate {
                    Image(systemName: "checkmark.circle.fill").font(.caption).padding(4)
                }
            }
            .opacity(enabled ? 1 : 0.53)
            .onHover { hovered = $0 }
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
                .frame(width: diameter - 16, height: diameter - 16)
        }.secondaryAction().buttonBorderShape(.circle)
            .controlSize(diameter < 44 ? .regular : .large)
            .frame(width: diameter, height: diameter)
            .disabled(!enabled)
            .accessibilityLabel(description).help(description)
    }
}
