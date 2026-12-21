import Foundation

// Local simulation. No session, network transport, or persisted changes.
public struct PreviewHeater {
    public let device: Heater
    private var state: Object = ["connected": true, "power_switch": true, "hvacmode": "heat",
        "mode": "eco", "ecolevel": 21, "temperature": 19.5, "mute_switch": false, "dispmode": true, "childlock_switch": false]
    public init(nativeFahrenheit: Bool = false) {
        if nativeFahrenheit {
            state["temperature"] = 67
            state["ecolevel"] = 70
        }
        let presets = ["eco", "h1", "h2", "h3"]
        let map = Dictionary(uniqueKeysWithValues: presets.map { mode in
            (mode, ["controls": [["directive_name": "mode", "directive_value": mode]]])
        })
        let config: Object = [
            "heater_entity_config": ["temperature_range": nativeFahrenheit ? [41, 85] : [5, 35], "temperature_unit": nativeFahrenheit ? "fahrenheit" : "celsius",
                "hvac_modes": ["off", "heat", "fan_only"], "preset_modes": presets, "hvac_mode_relate_map": map] as Object,
            "toggle_entity_config": ["childLock": ["field": "childlock_switch", "operableWhenOff": true] as Object,
                                      "sound": ["field": "mute_switch", "labelName": "Mute panel"],
                                      "display": ["field": "dispmode", "labelName": "Display auto-off"]]
        ]
        device = Heater(["deviceSn": "preview", "deviceType": "heater", "deviceName": "Living room",
                         "model": "DR-HSH006S", "config": config])!
    }

    public static func fan() -> PreviewHeater {
        let config: Object = [
            "fan_entity_config": ["speed_range": [1, 12], "preset_modes": ["normal", "natural", "sleep", "auto"]] as Object,
            "toggle_entity_config": ["sound": ["field": "mute_switch", "labelName": "Mute panel"]]
        ]
        let device = Heater(["deviceSn": "preview-fan", "deviceType": "fan", "deviceName": "Bedroom fan",
                             "model": "Tower fan", "config": config])!
        return PreviewHeater(device: device, state: ["connected": true, "power_switch": true,
            "mode": "normal", "speed": 5, "oscillate": true, "mute_switch": false])
    }

    private init(device: Heater, state: Object) {
        self.device = device
        self.state = state
    }

    public mutating func simulateOffset(_ offset: Int) {
        guard (-4...4).contains(offset) else { return }
        if device.climate["temperature_unit"] as? String == "fahrenheit" {
            state["temperature"] = 67.0 + 0.9 * Double(offset)
        }
    }

    public func read() throws -> Reading { try Reading(state, device: device) }
    public mutating func apply(_ change: Change) throws -> Reading {
        guard change.id == device.id else { throw CloudError.changed }
        state.merge(change.fields) { _, value in value }
        if !device.isFan && change.fields["mode"] != nil { state["hvacmode"] = "heat" }
        return try read()
    }
}
