import Foundation

/// The reported family selects a protocol, never a fixed set of speeds or presets.
public enum DeviceFamily: String {
    case heater = "Space heater"
    case fan = "Fan"
    case circulation = "Circulation fan"
    case ceiling = "Ceiling fan"
    case cooler = "Evaporative cooler"

    init?(type: String?, model: String) {
        let code = model.uppercased()
        let prefix = (code.hasPrefix("DR-") ? code.dropFirst(3) : code[...]).prefix(3)
        let known: DeviceFamily?
        switch prefix {
        case "HSH": known = .heater
        case "HTF": known = .fan
        case "HPF", "HAF": known = .circulation
        case "HCF": known = .ceiling
        case "HEC": known = .cooler
        default: known = nil
        }
        // A purifier, AC or humidifier may have a fan_entity_config too.
        // Never infer a supported appliance just from the presence of a motor.
        switch type?.lowercased().filter({ !"_ -".contains($0) }) {
        case "heater": self = .heater
        case "fan":
            guard known != .heater else { return nil }
            self = known ?? .fan
        case "towerfan": self = .fan
        case "circulationfan", "pedestalfan", "aircirculator": self = .circulation
        case "ceilingfan", "rgblightceilingfan": self = .ceiling
        case "hec": self = .cooler
        case nil, "":
            guard let known else { return nil }
            self = known
        case "spaceheater" where known == .heater: self = .heater
        case let code? where code == prefix.lowercased():
            guard let known else { return nil }
            self = known
        default: return nil
        }
        if let known, known != self { return nil }
    }
}

extension Heater {
    var fanConfig: Object { config["fan_entity_config"] as? Object ?? [:] }

    static func speed(_ raw: Any?) -> Int? {
        guard let n = number(raw), (1...100).contains(n) else { return nil }
        return Int(exactly: n)
    }

    public var speedRange: ClosedRange<Int>? {
        guard let bounds = fanConfig["speed_range"] as? [Any], bounds.count == 2,
              let min = Self.speed(bounds[0]), let max = Self.speed(bounds[1]), min <= max else { return nil }
        return min...max
    }

    private func options(_ raw: Any?, allowOff: Bool) -> [String] {
        var seen = Set<String>()
        return (raw as? [String] ?? []).filter {
            let key = $0.lowercased()
            return (1...64).contains($0.count) && $0 == $0.trimmingCharacters(in: .whitespacesAndNewlines)
                && !$0.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
                && (allowOff || !["off", "on", "power", "standby"].contains(key))
                && seen.insert(key).inserted
        }
    }

    var fanModes: [Mode] {
        options(fanConfig["preset_modes"], allowOff: false).map { token in
            let value = family == .cooler ? token.prefix(1).uppercased() + token.dropFirst().lowercased() : token
            let label = token.replacingOccurrences(of: "_", with: " ").capitalized
            return Mode(id: token, name: label, fields: ["mode": value], standaloneFan: true)
        }
    }

    func swingOptions(in state: Object) -> [String] {
        guard let current = string(state["oscmode"]),
              let selectors = config["select_entity_config"] as? [Object] else { return [] }
        for item in selectors {
            guard string(item["selector"]) == "DreoGenericModeSelect",
                  let map = item["selector_mappings"] as? Object,
                  string(map["directive_name"]) == "oscmode",
                  string(map["state_attr_name"]) == "oscmode",
                  permitsSwing(map["status_available_dependencies"], state: state) else { continue }
            let choices = options(map["options"], allowOff: true)
            if choices.contains(current) { return choices }
        }
        return []
    }

    // The Open API selector describes availability against coordinator properties.
    // Unknown dependencies cannot safely enable an oscillation command.
    private func permitsSwing(_ dependencies: Any?, state: Object) -> Bool {
        guard let dependencies else { return true }
        guard let rules = dependencies as? [Object] else { return false }
        var result: Bool?
        for rule in rules {
            let condition = string(rule["condition"])?.lowercased() ?? "and"
            guard let field = string(rule["directive_name"]), ["and", "or"].contains(condition),
                  let allowed = rule["dependency_values"] as? [Any], !allowed.isEmpty else { return false }
            let key = ["is_on": "power_switch", "available": "connected", "speed_level": "speed"][field] ?? field
            guard let observed = state[key] else { return false }
            let match = allowed.contains { value in
                if ["power_switch", "connected"].contains(key), let actual = flag(observed) {
                    return actual == flag(value)
                }
                return String(describing: observed) == String(describing: value)
            }
            if let previous = result { result = condition == "or" ? previous || match : previous && match }
            else { result = match }
        }
        return result ?? true
    }
}
