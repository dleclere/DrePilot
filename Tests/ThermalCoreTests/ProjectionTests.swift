import Foundation
import XCTest
@testable import ThermalCore

final class ProjectionTests: XCTestCase {
    private var device: Heater {
        let config: Object = ["heater_entity_config": [
            "hvac_modes": ["heat", "fan_only"],
            "preset_modes": ["eco", "h2", "fan_only"],
            "temperature_unit": "celsius", "temperature_range": [5, 35],
            "hvac_mode_relate_map": [
                "eco": ["controls": [["directive_name": "mode", "directive_value": "eco"]]],
                "h2": ["controls": [["directive_name": "mode", "directive_value": "heat"],
                       ["directive_name": "htalevel", "directive_value": 2]]],
                "fan_only": ["controls": [["directive_name": "mode", "directive_value": "fan_only"]]]
            ]
        ]]
        return Heater(["deviceSn": "projection", "deviceType": "heater", "model": "DR-HSH006S",
                       "config": config])!
    }

    private func reading(_ raw: Object = ["connected": true, "power_switch": true, "mode": "eco",
                                          "ecolevel": 20, "temperature": 19, "childlock_switch": false]) throws -> Reading {
        try Reading(raw, device: device, time: Date(timeIntervalSince1970: 1_000))
    }

    func testReadingProjectionAppliesPowerTargetToggleAndRetainsSnapshot() throws {
        let original = try reading()
        let projected = original.projecting(.target(22)).projecting(.toggle("childlock_switch", true))
            .projecting(.power(false))
        XCTAssertEqual(projected.target, 22)
        XCTAssertEqual(projected.locked, true)
        XCTAssertEqual(projected.on, false)
        XCTAssertEqual(projected.online, original.online)
        XCTAssertEqual(projected.room, original.room)
        XCTAssertEqual(projected.device.id, original.device.id)
        XCTAssertEqual(projected.time, original.time)
        XCTAssertEqual(original.target, 20)
        XCTAssertEqual(original.on, true)
    }

    func testModeProjectionHandlesMappedHeatFanAndEco() throws {
        let original = try reading()
        let heat = original.projecting(.mode("h2"))
        XCTAssertEqual(heat.modeID, "h2")
        XCTAssertEqual(heat.state["htalevel"] as? Int, 2)
        XCTAssertEqual(heat.state["hvacmode"] as? String, "heat")
        let fan = heat.projecting(.mode("fan_only"))
        XCTAssertTrue(fan.fanOnly)
        XCTAssertEqual(fan.modeID, "fan_only")
        let eco = fan.projecting(.mode("eco"))
        XCTAssertEqual(eco.modeID, "eco")
        XCTAssertTrue(eco.eco)
    }

    func testHomeProjectionOverlaysFieldsAndPreservesDiagnosticsAndTime() {
        let observed = Date(timeIntervalSince1970: 2_000)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let state = HomeState(id: "projection", values: ["connected": true, "tempoffset": 0,
            "coollevel": 1, "winopenon": false, "wrong": 7, "timeroff": ["du": 0]], time: observed)
        let result = state.projecting(.offset(2), at: date).projecting(.fan(3), at: date)
            .projecting(.window(true), at: date).projecting(.timer(15), at: date)
        XCTAssertEqual(result.id, state.id)
        XCTAssertEqual(result.time, observed)
        XCTAssertEqual(result.offset, 2)
        XCTAssertEqual(result.fan, 3)
        XCTAssertEqual(result.window, true)
        XCTAssertEqual(result.timerOff, 15)
        XCTAssertEqual(result.offDate, date.addingTimeInterval(15 * 60))
        XCTAssertEqual(result.fault, 7)
        XCTAssertEqual(state.offset, 0)
        XCTAssertEqual(state.timerOff, 0)
    }
}
