import XCTest
@testable import ThermalCore

/// Synthetic Open API profiles. The model codes exercise discovery, not claims
/// about which firmware supplies a particular capability.
final class DeviceProfileTests: XCTestCase {
    private func device(_ type: String = "fan", model: String = "test", config: Object = [:]) throws -> Heater {
        try XCTUnwrap(Heater(["deviceSn": "one", "model": model, "deviceType": type, "config": config]))
    }

    private func fan(_ range: Any, modes: [String] = ["Normal", "Auto", "Sleep"]) throws -> Heater {
        try device(config: ["fan_entity_config": ["speed_range": range, "preset_modes": modes]])
    }

    private let state: Object = ["connected": true, "power_switch": true, "mode": "Auto", "speed": 3]

    func testDiscoveryUsesDeviceCategoryAndRejectsConflictingOrUnrelatedRecords() throws {
        for (type, family) in [("heater", DeviceFamily.heater), ("fan", .fan), ("tower_fan", .fan),
                               ("circulation_fan", .circulation), ("pedestalFan", .circulation),
                               ("ceiling_fan", .ceiling), ("rgblight_ceiling_fan", .ceiling), ("hec", .cooler)] {
            let d = try device(type)
            XCTAssertEqual(d.family, family)
            XCTAssertEqual(d.isFan, family != .heater)
            XCTAssertFalse(d.isAtom)
        }
        for (model, family) in [("DR-HSH040S", DeviceFamily.heater), ("HTF007S", .fan),
                                ("DR-HAF001S", .circulation), ("HPF015S", .circulation),
                                ("HCF001S", .ceiling), ("DR-HEC006S", .cooler)] {
            XCTAssertEqual(Heater(["sn": "sample", "model": model])?.family, family)
        }
        for type in ["hap", "hac", "humidifier", "dehumidifier", "other"] {
            XCTAssertNil(Heater(["deviceSn": "unknown", "deviceType": type, "config": ["fan_entity_config": ["speed_range": [1, 6]]]]))
        }
        XCTAssertNil(Heater(["deviceType": "fan", "model": "DR-HSH006S", "deviceSn": "wrong"]))
        XCTAssertNil(Heater(["deviceType": "heater", "model": "DR-HTF007S", "deviceSn": "wrong"]))
        XCTAssertFalse(try device("heater", model: "DR-HSH006S-other").isAtom)
    }

    func testV2AliasesAndReportedStateNeverTreatDesiredAsConfirmed() throws {
        let d = try XCTUnwrap(Heater(["serial_number": "tower", "type": "fan", "alias": "Desk",
                                     "productName": "DR-HTF007S", "config": PreviewHeater.fan().device.config], v2: true))
        XCTAssertEqual(d.name, "Desk")
        XCTAssertEqual(d.model, "DR-HTF007S")
        let current = try Reading(["available": "online", "properties": ["speed": 3, "power_switch": true] as Object,
                                   "desired": ["speed": 7]], device: d)
        XCTAssertTrue(current.online)
        XCTAssertEqual(current.fanSpeed, 3)
        XCTAssertFalse(try current.change(.fanSpeed(7)).confirmed(by: current))
        XCTAssertFalse(try Reading(["status": "offline", "power_switch": true], device: d).online)
        XCTAssertThrowsError(try Reading(["serial_number": "other"], device: d))
        XCTAssertNil(Heater(["deviceSn": "one", "serial_number": "another", "deviceType": "fan"]))
    }

    func testNativeFanRangesReadbackAndProjections() throws {
        for max in [4, 6, 8, 9, 10, 12, 16, 100] {
            let d = try fan([1, max])
            let current = try Reading(["reported": state], device: d)
            XCTAssertFalse(current.eco)
            XCTAssertFalse(current.fanOnly)
            XCTAssertFalse(current.canSetTarget)
            XCTAssertTrue(current.canSetFanSpeed)
            XCTAssertNil(current.room)
            XCTAssertEqual(current.fanSpeedRange, 1...max)
            let edit = try current.change(.fanSpeed(max))
            XCTAssertEqual(edit.fields as? [String: Int], ["speed": max])
            XCTAssertFalse(edit.confirmed(by: current))
            let preview = current.projecting(edit.action).projecting(.mode("Sleep"))
            XCTAssertEqual(preview.modeID, "Sleep")
            XCTAssertEqual(preview.fanSpeed, max)
            XCTAssertEqual(preview.time, current.time)
            XCTAssertNil(preview.state["hvacmode"])
            XCTAssertEqual(current.fanSpeed, 3)
            XCTAssertTrue(edit.confirmed(by: preview))
            XCTAssertFalse(edit.confirmed(by: preview.projecting(.power(false))))
            for action in [Action.target(22), .nativeTarget(78), .fanSpeed(0), .fanSpeed(max + 1),
                           .fanSpeed(3), .mode("heat"), .mode("sleep")] {
                XCTAssertThrowsError(try current.change(action))
            }
        }
    }

    func testSpeedDoesNotGuessBoundsOrOverrideLockFreshnessOrPower() throws {
        for bad in [[], [1], [1, 4, 8], [0, 12], [6, 1], [1.5, 4.0], [1, 1e90], [true, 6], [1, "nan"]] as [Any] {
            let r = try Reading(state, device: fan(bad))
            XCTAssertNil(r.fanSpeedRange)
            XCTAssertEqual(r.fanSpeed, 3)
            XCTAssertThrowsError(try r.change(.fanSpeed(2)))
        }
        let d = try fan([2, 8])
        for bad in [["speed": 9], ["speed": NSNull()], ["speed": false], ["speed": 1.5], ["power_switch": false],
                    ["connected": false], ["childlock_switch": true]] as [Object] {
            let r = try Reading(state.merging(bad) { _, value in value }, device: d)
            XCTAssertFalse(r.canSetFanSpeed)
            XCTAssertThrowsError(try r.change(.fanSpeed(5)))
        }
        let stale = try Reading(state, device: d, time: Date().addingTimeInterval(-46))
        XCTAssertThrowsError(try stale.change(.fanSpeed(4)))
        XCTAssertThrowsError(try Reading(["state": ["sn": "another"]], device: d))
        XCTAssertThrowsError(try Reading(["devicesn": "one", "deviceSn": "another"], device: d))
        let r = try Reading(state, device: d)
        XCTAssertThrowsError(try r.change(.fanSpeed(1)))
        XCTAssertTrue(try r.change(.fanSpeed(2)).confirmed(by: r.projecting(.fanSpeed(2))))
    }

    func testOnlyKnownDirectivesAndAdvertisedModesAreWritable() throws {
        let d = try fan([1, 4], modes: ["Normal", "normal", "Auto", "sleep_breeze", "off", "", "ON"])
        let current = try Reading(state.merging(["oscillate": true, "light_switch": false, "temperature": 73,
            "ecolevel": 70, "hvacmode": "fan_only"]) { _, new in new }, device: d)
        XCTAssertEqual(d.modes.map(\.id), ["Normal", "Auto", "sleep_breeze"])
        XCTAssertEqual(current.modeName, "Auto")
        XCTAssertNil(current.room)
        XCTAssertNil(current.target)
        XCTAssertEqual(try current.change(.mode("sleep_breeze")).fields as? [String: String], ["mode": "sleep_breeze"])
        XCTAssertEqual(try current.change(.toggle("oscillate", false)).fields as? [String: Bool], ["oscillate": false])
        XCTAssertThrowsError(try current.change(.toggle("light_switch", true)))
        XCTAssertThrowsError(try current.change(.toggle("power_switch", false)))
        let cooler = try device("hec", config: ["fan_entity_config": ["preset_modes": ["normal", "turbo"]]])
        let mist = try Reading(state, device: cooler)
        XCTAssertEqual(try mist.change(.mode("turbo")).fields as? [String: String], ["mode": "Turbo"])
        XCTAssertTrue(try mist.change(.mode("turbo")).confirmed(by: mist.projecting(.mode("turbo"))))
    }

    func testCirculatorSwingRespectsSelectorAndAvailability() throws {
        let map: Object = ["directive_name": "oscmode", "state_attr_name": "oscmode",
            "options": ["Off", "Horizontal", "Vertical", "Both"],
            "status_available_dependencies": [["directive_name": "is_on", "dependency_values": [true]] as Object,
                ["directive_name": "mode", "dependency_values": ["Auto"]]]]
        func circulation(_ mapping: Object) throws -> Heater {
            try device("circulation_fan", config: ["select_entity_config": [
                ["selector": "DreoGenericModeSelect", "selector_mappings": mapping] as Object]])
        }
        var values = state
        values["oscmode"] = "Off"
        let r = try Reading(values, device: circulation(map))
        XCTAssertEqual(r.swingOptions.count, 4)
        let edit = try r.change(.swing("Both"))
        XCTAssertEqual(edit.fields as? [String: String], ["oscmode": "Both"])
        XCTAssertTrue(edit.confirmed(by: r.projecting(.swing("Both"))))
        XCTAssertThrowsError(try r.change(.swing("Unknown")))
        let bad = map.merging(["directive_name": "power_switch"]) { _, new in new }
        XCTAssertTrue(try Reading(values, device: circulation(bad)).swingOptions.isEmpty)
        values["mode"] = "Sleep"
        XCTAssertThrowsError(try Reading(values, device: circulation(map)).change(.swing("Both")))
    }

    func testCeilingLightIsIndependentOfMotorAndFanMayHaveTemperatureSensor() throws {
        let d = try device("rgblight_ceiling_fan", config: ["sensor_entity_config": [
            "temperature": ["sensor_unit": "fahrenheit", "state_attr_name": "room_temp"]]])
        let r = try Reading(["connected": true, "power_switch": false, "room_temp": 68, "light_switch": false], device: d)
        XCTAssertEqual(r.room, 20)
        XCTAssertFalse(r.canSetTarget)
        XCTAssertEqual(try r.change(.toggle("light_switch", true)).fields as? [String: Bool], ["light_switch": true])
        XCTAssertEqual(r.projecting(.toggle("light_switch", true)).on, false)
        XCTAssertThrowsError(try r.change(.fanSpeed(1)))
    }

    func testHybridHeaterSpeedRequiresFanOnlyAndAdvertisedRange() throws {
        var config = PreviewHeater(nativeFahrenheit: true).device.config
        config["fan_entity_config"] = ["speed_range": [1, 12], "preset_modes": ["Sleep", "Turbo"]] as Object
        let hybrid = try device("heater", model: "DR-HSH016S", config: config)
        var values = state
        values["mode"] = "eco"
        values["ecolevel"] = 72
        values["hvacmode"] = "heat"
        let heating = try Reading(values, device: hybrid)
        XCTAssertTrue(heating.canSetTarget)
        XCTAssertNil(heating.fanSpeed)
        XCTAssertThrowsError(try heating.change(.fanSpeed(9)))
        XCTAssertThrowsError(try heating.change(.mode("Turbo")))
        values["hvacmode"] = "fan_only"
        let fanOnly = try Reading(values, device: hybrid)
        XCTAssertTrue(fanOnly.fanOnly)
        XCTAssertFalse(fanOnly.eco)
        XCTAssertFalse(fanOnly.canSetTarget)
        XCTAssertEqual(try fanOnly.change(.fanSpeed(9)).fields as? [String: Int], ["speed": 9])
        XCTAssertFalse(try fanOnly.change(.fanSpeed(9)).confirmed(by: heating))
    }
}

extension DeviceProfileTests {
    func testFiveLevelHeaterWithMultiFieldPresetsAndWiderFahrenheitRange() throws {
        var mapping: [String: Object] = ["eco": ["controls": [["directive_name": "mode", "directive_value": "eco"]]]]
        for n in 1...5 {
            mapping["h" + String(n)] = ["controls": [
                ["directive_name": "mode", "directive_value": "heat"] as Object,
                ["directive_name": "htalevel", "directive_value": n] as Object]]
        }
        // The selector and the controls map need not use the same letter case.
        let climate: Object = ["hvac_modes": ["off", "heat", "FAN_ONLY"], "preset_modes": ["H1", "H2", "H3", "H4", "H5", "Eco"],
                               "hvac_mode_relate_map": mapping, "temperature_range": [41, 95], "temperature_unit": "fahrenheit"]
        let d = try device("heater", model: "DR-HSH016S", config: ["heater_entity_config": climate])
        let r = try Reading(["connected": true, "power_switch": true, "hvacmode": "heat", "mode": "eco",
                             "ecolevel": 90, "temperature": 68], device: d)
        XCTAssertEqual(d.modes.map(\.name), ["Eco", "H1", "H2", "H3", "H4", "H5", "Fan only"])
        XCTAssertEqual(r.room, 20)
        XCTAssertEqual(r.limits, 5...35)
        XCTAssertEqual(try r.change(.nativeTarget(95)).fields as? [String: Int], ["ecolevel": 95])
        XCTAssertThrowsError(try r.change(.nativeTarget(96)))
        let edit = try r.change(.mode("H5"))
        XCTAssertEqual(edit.fields["mode"] as? String, "heat")
        XCTAssertEqual(edit.fields["htalevel"] as? Int, 5)
        let result = try Reading(["connected": true, "power_switch": true, "hvacmode": "heat",
                                  "mode": "heat", "htalevel": "5"], device: d)
        XCTAssertEqual(result.modeName, "H5")
        XCTAssertTrue(edit.confirmed(by: result))
        XCTAssertFalse(result.canSetTarget)
        XCTAssertTrue(try Reading(["hvacmode": "FAN_ONLY"], device: d).fanOnly)
    }

    func testHeaterDoesNotGuessControlsForUnknownOrMalformedProfiles() throws {
        let unsafe: Object = ["controls": [["directive_name": "power_switch", "directive_value": 1] as Object]]
        let climate: Object = ["temperature_range": [5, 40], "temperature_unit": "celsius",
                               "preset_modes": ["H1", "H2", "Eco"], "hvac_mode_relate_map": ["H2": unsafe]]
        let d = try device("heater", model: "DR-HSH040S", config: ["heater_entity_config": climate])
        let r = try Reading(["connected": true, "power_switch": true, "temperature": 22, "mode": "eco", "ecolevel": 20], device: d)
        XCTAssertEqual(r.room, 22)
        XCTAssertTrue(d.modes.isEmpty)
        XCTAssertThrowsError(try r.change(.mode("H2")))
        XCTAssertThrowsError(try r.change(.target(21)))
        XCTAssertThrowsError(try r.change(.fanSpeed(2)))
        XCTAssertNoThrow(try r.change(.power(false)))
        XCTAssertThrowsError(try Reading(["state": ["serialNumber": "other"], "reported": ["serialNumber": "one"]], device: d))
    }

    func testThermostatAndSensorCanReportDifferentUnits() throws {
        var config = PreviewHeater(nativeFahrenheit: true).device.config
        config["sensor_entity_config"] = ["temperature": ["sensor_unit": "celsius"]]
        let d = try device("heater", config: config)
        let r = try Reading(["connected": true, "power_switch": true, "mode": "eco", "temperature": 18.5, "ecolevel": 68], device: d)
        XCTAssertEqual(r.room, 18.5)
        XCTAssertEqual(r.preciseTarget, 20)
        XCTAssertEqual(try r.change(.target(21)).fields as? [String: Int], ["ecolevel": 70])
    }
}
