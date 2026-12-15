import Foundation

func string(_ value: Any?) -> String? {
    guard let text = value as? String, !text.isEmpty else { return nil }
    return text
}
func flag(_ value: Any?) -> Bool? {
    switch value {
    case let x as NSNumber where x == 0 || x == 1: return x.boolValue
    case let x as String:
        switch x.lowercased() {
        case "true", "on", "1": return true
        case "false", "off", "0": return false
        default: return nil
        }
    default: return nil
    }
}
func number(_ value: Any?) -> Double? {
    if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite {
        return n.doubleValue
    }
    if let s = value as? String, let n = Double(s), n.isFinite { return n }
    return nil
}

public struct Mode: Identifiable {
    public let id: String
    public let name: String
    public var isEco: Bool { ["eco", "auto"].contains(id.lowercased()) }
    public var isFan: Bool { ["fan_only", "coolair", "fan"].contains(id.lowercased()) }
    let fields: Object
}

public struct Extra: Identifiable {
    public let id: String
    public let name: String
    public let icon: String
    public let value: Bool
    public let whenOff: Bool
}

public struct Heater: Identifiable {
    public let id: String
    public let name: String
    public let model: String
    public let moduleVersion: String?
    public let mcuVersion: String?
    public var isAtom: Bool { model.uppercased().replacingOccurrences(of: "DR-", with: "").hasPrefix("HSH006S") }
    let v2: Bool
    let config: Object
    var climate: Object { config["heater_entity_config"] as? Object ?? [:] }
    var mapping: [String: Object] { climate["hvac_mode_relate_map"] as? [String: Object] ?? [:] }
    public init?(_ item: Object, v2: Bool = false) {
        guard let sn = string(item["deviceSn"] ?? item["devicesn"] ?? item["serialNumber"] ?? item["sn"]) else { return nil }
        moduleVersion = string(item["moduleFirmwareVersion"])
        mcuVersion = string(item["mcuFirmwareVersion"])
        model = string(item["model"] ?? item["deviceModel"]) ?? "Dreo"
        let type = string(item["deviceType"] ?? item["category"] ?? item["type"])?.lowercased()
        let known = model.uppercased().hasPrefix("DR-HSH") || model.uppercased().hasPrefix("HSH")
        guard type == "heater" || (known && (type == nil || type == "hsh" || type == "space_heater")) else { return nil }
        id = sn
        name = string(item["deviceName"] ?? item["nickname"] ?? item["name"]) ?? "Space heater"
        self.v2 = v2
        config = item["config"] as? Object ?? [:]
    }

    public var modes: [Mode] {
        let hvac = climate["hvac_modes"] as? [String] ?? []
        let presets = climate["preset_modes"] as? [String] ?? []
        var seen = Set<String>()
        var result: [Mode] = []
        // Never pass through arbitrary cloud-supplied command fields.
        for preset in presets {
            let key = preset.lowercased()
            guard ["eco", "auto", "h1", "h2", "h3", "h4", "h5", "low", "medium", "high", "hotair", "coolair", "fan_only"].contains(key),
                  let values = mapping[preset]?["controls"] as? [Object], !values.isEmpty else { continue }
            var fields: Object = [:]
            for pair in values {
                guard let field = string(pair["directive_name"]),
                      ["mode", "htalevel", "hvacmode"].contains(field),
                      let value = pair["directive_value"], (value is String || number(value) != nil),
                      string(value)?.lowercased() != "off" else { break }
                fields[field] = value
            }
            guard fields.count == values.count, seen.insert(key).inserted else { continue }
            let label = ["eco": "Eco", "auto": "Eco", "coolair": "Fan only", "fan_only": "Fan only", "hotair": "Heat"][key]
                ?? (key.count == 2 ? key.uppercased() : key.capitalized)
            result.append(Mode(id: preset, name: label, fields: fields))
        }
        if hvac.contains("heat") && !result.contains(where: { !$0.isEco && !$0.isFan }) {
            result.append(Mode(id: "heat", name: "Heat", fields: ["hvacmode": "heat"]))
        }
        if hvac.contains("fan_only") && !result.contains(where: \.isFan) {
            result.append(Mode(id: "fan_only", name: "Fan only", fields: ["hvacmode": "fan_only"]))
        }
        return result.sorted { a, b in
            let rank: (Mode) -> Int = { $0.isEco ? 0 : ($0.isFan ? 2 : 1) }
            return (rank(a), a.name) < (rank(b), b.name)
        }
    }

    func extras(_ state: Object) -> [Extra] {
        let allowed = ["childlock_switch": ("Child lock", "lock"),
                       "oscillate": ("Oscillation", "arrow.left.and.right"),
                       "mute_switch": ("Mute panel", "speaker.slash"),
                       "led_switch": ("Display", "lightbulb"),
                       "dispmode": ("Display auto-off", "display"),
                       "display_switch": ("Display", "display"),
                       "sound_switch": ("Panel sound", "speaker.wave.2")]
        let toggles = config["toggle_entity_config"] as? [String: Object] ?? [:]
        var seen = Set<String>()
        return toggles.values.compactMap { item -> Extra? in
            guard let field = string(item["field"]), let descriptor = allowed[field],
                  let value = flag(state[field]), seen.insert(field).inserted else { return nil }
            let title = string(item["labelName"]) ?? descriptor.0
            return Extra(id: field, name: title, icon: descriptor.1, value: value, whenOff: flag(item["operableWhenOff"]) == true)
        }.sorted { $0.id < $1.id }
    }
}

public enum Action: Equatable {
    case power(Bool), target(Int), nativeTarget(Int), mode(String), toggle(String, Bool)
}

public struct Change {
    let id: String
    let fields: Object
    public let action: Action
    public func confirmed(by reading: Reading) -> Bool {
        guard id == reading.device.id, reading.online else { return false }
        switch action {
        case .power(let value): return reading.on == value
        case .mode(let key): return reading.on == true && reading.modeID?.lowercased() == key.lowercased()
        case .target, .nativeTarget: return reading.on == true && reading.eco && number(fields["ecolevel"]) == number(reading.state["ecolevel"])
        case .toggle(let key, let value): return flag(reading.state[key]) == value
        }
    }
}

public struct Reading {
    public let device: Heater
    public let online: Bool
    public let on: Bool?
    public let modeID: String?
    public let reportedMode: String?
    public let room: Double?
    public let target: Int?
    public let limits: ClosedRange<Int>?
    public let locked: Bool
    public let extras: [Extra]
    public let time: Date
    public var eco: Bool { ["eco", "auto"].contains(modeID?.lowercased() ?? "") }
    public var modeName: String { device.modes.first { $0.id == modeID }?.name ?? reportedMode?.capitalized ?? "Unknown" }
    public var canSetTarget: Bool { on == true && eco && limits != nil && target != nil }
    public let fahrenheit: Bool
    public let nativeLimits: ClosedRange<Int>?
    public let nativeTarget: Int?
    public var preciseTarget: Double? {
        nativeTarget.map { fahrenheit ? Double($0 - 32) * 5 / 9 : Double($0) } ?? target.map(Double.init)
    }
    public var fanOnly: Bool { device.modes.contains { $0.id == modeID && $0.isFan } }
    let state: Object

    public init(_ raw: Object, device: Heater, time: Date = Date()) throws {
        try self.init(raw, device: device, time: time, displayMode: nil)
    }

    init(_ raw: Object, device: Heater, time: Date, displayMode: String?) throws {
        self.device = device
        self.time = time
        var values = raw
        for field in ["state", "status", "properties", "reported"] {
            if let inner = values[field] as? Object { values.merge(inner) { _, v in v } }
        }
        for item in [raw, values] {
            if let serial = string(item["deviceSn"] ?? item["devicesn"]), serial != device.id { throw CloudError.changed }
        }
        state = values
        online = flag(values["connected"] ?? values["online"] ?? values["isOnline"]) == true
        on = flag(values["power_switch"])
        locked = ["childlock_switch", "childlockon", "child_lock", "childlock"].contains { flag(values[$0]) == true }
        extras = device.extras(values)
        let hvac = string(values["hvacmode"])
        let report = hvac.flatMap { device.mapping[$0]?["report"] as? Object }
        let mode = string(report?["directive_value"]) ?? string(values["mode"])
        reportedMode = mode ?? hvac
        let modes = device.modes
        let exact = modes.first { item in
            item.fields.allSatisfy { k, v in
                guard let observed = values[k] else { return false }
                return String(describing: observed).lowercased() == String(describing: v).lowercased()
            }
        }
        if let displayMode { modeID = displayMode }
        else if hvac == "fan_only" { modeID = modes.first(where: \.isFan)?.id ?? "fan_only" }
        else if let mode, let advertised = modes.first(where: { $0.id.lowercased() == mode.lowercased() }) {
            modeID = advertised.id
        } else if let exact { modeID = exact.id }
        else { modeID = mode ?? hvac }
        let config = device.climate
        let range = (config["temperature_range"] as? [Any] ?? []).compactMap(number)
        let unit = string(config["temperature_unit"] ?? values["temp_units"])?.lowercased()
        let f: Bool?
        switch unit {
        case "celsius", "c", "°c": f = false
        case "fahrenheit", "f", "°f": f = true
        default:
            if range.count == 2, range[0] >= 41, range[1] <= 95 { f = true }
            else if range.count == 2, range[0] >= 5, range[1] <= 35 { f = false }
            else { f = nil }
        }
        fahrenheit = f ?? false
        func celsius(_ n: Double) -> Double { f == true ? (n - 32) * 5 / 9 : n }
        if let temp = number(values["temperature"]), f != nil, (-50...100).contains(celsius(temp)) { room = celsius(temp) }
        else { room = nil }
        // Never infer a writable setpoint from a room reading or a missing range.
        if let f, range.count == 2, range[0] < range[1], range[0] >= (f ? 41 : 5),
           range[1] <= (f ? 95 : 35), let level = number(values["ecolevel"]),
           (range[0]...range[1]).contains(level) {
            let low = Int(ceil(celsius(range[0]))), high = Int(floor(celsius(range[1])))
            let value = Int(celsius(level).rounded())
            limits = low < high ? low...high : nil
            target = value
            let start = Int(ceil(range[0])), end = Int(floor(range[1]))
            nativeLimits = start < end ? start...end : nil
            nativeTarget = level.rounded() == level ? Int(level) : nil
        } else { target = nil; limits = nil; nativeLimits = nil; nativeTarget = nil }
    }

    public func change(_ action: Action, now: Date = Date()) throws -> Change {
        guard online, let on, (0...45).contains(now.timeIntervalSince(time)) else { throw CloudError.changed }
        guard !locked || action == .power(false) || action == .toggle("childlock_switch", false) else { throw CloudError.incompatible }
        let fields: Object
        switch action {
        case .power(let value) where value != on:
            fields = ["power_switch": value]
        case .nativeTarget(let value) where canSetTarget && nativeLimits?.contains(value) == true &&
              nativeTarget != nil && value != nativeTarget:
            fields = ["ecolevel": value]
        case .target(let c) where canSetTarget && limits?.contains(c) == true && c != target:
            fields = ["ecolevel": fahrenheit ? Int(ceil(Double(c) * 9 / 5 + 32)) : c]
        case .mode(let key) where on && key != modeID:
            guard let preset = device.modes.first(where: { $0.id == key }) else { throw CloudError.incompatible }
            fields = preset.fields
        case .toggle(let key, let value):
            guard extras.contains(where: { $0.id == key && $0.value != value && (on || $0.whenOff) })
                else { throw CloudError.incompatible }
            fields = [key: value]
        default: throw CloudError.incompatible
        }
        return Change(id: device.id, fields: fields, action: action)
    }
}
