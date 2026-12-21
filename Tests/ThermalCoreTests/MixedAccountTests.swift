import Foundation
import XCTest
@testable import ThermalCore
@testable import DrePilot

// Exercise discovery, serialization, optimistic controls, readback and widgets
// together. All responses come from this fixture, including login and renewal.
private final class MixedHousehold: Transport {
    var includeHeater = true
    var includeFan = true
    var apply = true
    var v2Status = 200
    var writes: [Object] = []
    var fanState: Object = ["deviceSn": "bedroom", "connected": true, "power_switch": true,
                            "speed": 4, "mode": "normal", "oscillate": false]
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        func reply(_ payload: Any) throws -> (Data, Int) {
            (try JSONSerialization.data(withJSONObject: ["code": 0, "data": payload]), 200)
        }
        let url = try XCTUnwrap(request.url)
        let serial = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "deviceSn" }?.value
        let heater: Object = ["deviceSn": "den", "deviceName": "Den", "deviceType": "heater",
                              "model": "DR-HSH006S", "config": PreviewHeater().device.config]
        let fan: Object = ["deviceSn": "bedroom", "deviceName": "Bedroom", "deviceType": "fan",
                           "model": "DR-HTF006S", "config": PreviewHeater.fan().device.config]
        switch url.path {
        case "/api/oauth/login": return try reply(["access_token": "fixture:EU"])
        case "/api/device/list": return try reply(includeHeater ? [heater] : [])
        case "/api/v2/device/list":
            if v2Status != 200 { return (Data(), v2Status) }
            let items = (includeFan ? [fan, fan] : []) + (includeHeater ? [heater] : [])
            return try reply(["list": items])
        case "/api/device/state":
            XCTAssertEqual(serial, "den")
            return try reply(["deviceSn": "den", "connected": true, "power_switch": true,
                              "mode": "eco", "ecolevel": 22, "temperature": 19.5] as Object)
        case "/api/v2/device/state":
            XCTAssertEqual(serial, "bedroom")
            return try reply(["state": fanState])
        case "/api/v2/device/control":
            XCTAssertEqual(request.httpMethod, "POST")
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? Object)
            XCTAssertEqual(body["devicesn"] as? String, "bedroom")
            let desired = try XCTUnwrap(body["desired"] as? Object)
            writes.append(desired)
            if apply { fanState.merge(desired) { _, new in new } }
            return try reply(["accepted": true])
        default: XCTFail("Unexpected request to " + url.path); throw CloudError.badData
        }
    }
}

@MainActor
final class MixedAccountTests: XCTestCase {
    private func connect(_ transport: MixedHousehold) async -> Controller {
        let model = Controller(service: Cloud(transport: transport), storage: InMemorySessions(), wait: { _ in })
        await model.login(email: "test@example.invalid", password: "fixture", remember: false)
        return model
    }

    func testBothDiscoveryVersionsAndOptimisticFanCommands() async throws {
        let api = MixedHousehold()
        let model = await connect(api)
        XCTAssertEqual(model.devices.map(\.id), ["den", "bedroom"])
        XCTAssertEqual(model.currentRoom(at: Date()), degrees(19.5))
        XCTAssertTrue(api.writes.isEmpty)
        let fan = try XCTUnwrap(model.devices.last)
        await model.choose(fan)
        XCTAssertNil(model.currentRoom(at: Date()))
        XCTAssertFalse(model.menuHeating(at: Date()))
        XCTAssertEqual(model.menuTooltip(at: Date()), "Bedroom · Normal · Speed 4")
        model.request(.fanSpeed(6), for: "den")
        XCTAssertFalse(model.syncing)
        for level in 5...9 { model.request(.fanSpeed(level), for: fan.id) }
        XCTAssertEqual(model.reading?.fanSpeed, 9)
        XCTAssertEqual(model.reported?.fanSpeed, 4)
        XCTAssertEqual(model.widgetReading(at: Date())?.fanSpeed, 4)
        await model.choose(model.devices[0])
        XCTAssertEqual(model.selected?.id, "bedroom")
        await model.finishSync()
        XCTAssertEqual(api.writes.count, 1)
        XCTAssertEqual(api.writes.first as? [String: Int], ["speed": 9])
        await model.send(.mode("sleep"), for: fan.id)
        await model.send(.toggle("oscillate", true), for: fan.id)
        let widget = try XCTUnwrap(model.widgetReading(at: Date()))
        XCTAssertEqual(widget.fanSpeed, 9)
        XCTAssertEqual(widget.isFan, true)
        XCTAssertEqual(widget.mode, "Sleep")
        XCTAssertNil(widget.target)
        XCTAssertNil(widget.room)
        XCTAssertTrue(widget.history.isEmpty)
        XCTAssertEqual(api.writes.last as? [String: Bool], ["oscillate": true])
        await model.discover()
        XCTAssertEqual(model.selected?.id, "bedroom")
        await model.choose(model.devices[0])
        XCTAssertNil(model.widgetReading(at: Date())?.fanSpeed)
        XCTAssertEqual(model.reading?.target, 22)
        XCTAssertFalse(model.available(.fanSpeed(5)))
    }

    func testFanOnlyAccountWhenLegacyListEmptyAndUnconfirmedSpeedRollsBack() async throws {
        let api = MixedHousehold()
        api.includeHeater = false
        api.apply = false
        let model = await connect(api)
        let fan = try XCTUnwrap(model.selected)
        XCTAssertTrue(fan.isFan)
        model.request(.fanSpeed(8), for: fan.id)
        XCTAssertEqual(model.reading?.fanSpeed, 8)
        await model.finishSync()
        XCTAssertEqual(api.writes.count, 1)
        XCTAssertEqual(model.reading?.fanSpeed, 4)
        XCTAssertEqual(model.notice, CloudError.notConfirmed.errorDescription)
        model.connectionInterrupted()
        XCTAssertFalse(model.available(.fanSpeed(2)))
        XCTAssertNil(model.widgetReading(at: Date())?.fanSpeed)
        await model.connectionRestored()
        XCTAssertEqual(model.reading?.fanSpeed, 4)
        XCTAssertTrue(model.available(.fanSpeed(2)))
        XCTAssertEqual(api.writes.count, 1)
    }

    func testRemovedDeviceNeverTransfersTimerToAnotherAppliance() async throws {
        let api = MixedHousehold()
        let model = await connect(api)
        await model.choose(try XCTUnwrap(model.devices.last))
        model.startMacTimer(15)
        let end = try XCTUnwrap(model.localEnd)
        api.includeFan = false
        await model.discover()
        XCTAssertEqual(model.selected?.id, "den")
        XCTAssertFalse(model.pendingTimer)
        XCTAssertTrue(model.warning?.contains("cancelled") == true)
        await model.tick(now: end)
        XCTAssertTrue(api.writes.isEmpty)
    }

    func testLegacyHeaterStillWorksWhenNewListUnavailable() async {
        let transport = MixedHousehold()
        transport.v2Status = 404
        let model = await connect(transport)
        XCTAssertEqual(model.selected?.id, "den")
        XCTAssertEqual(model.reading?.target, 22)
        XCTAssertTrue(transport.writes.isEmpty)
    }

    func testPreviewSeparatesAppliancesAndRunsOffTimerOnlyOnSelectedFan() async throws {
        let model = Controller(storage: InMemorySessions())
        model.startPreview()
        let heater = try XCTUnwrap(model.selected)
        let fan = try XCTUnwrap(model.devices.first(where: \.isFan))
        XCTAssertTrue(model.linked)
        await model.choose(fan)
        XCTAssertFalse(model.linked)
        XCTAssertNil(model.home)
        XCTAssertFalse(model.hasSensor)
        XCTAssertTrue(model.samples.isEmpty)
        XCTAssertFalse(model.canSend(.fan(2)))
        await model.send(.fanSpeed(10), for: fan.id)
        model.startMacTimer(15)
        let end = try XCTUnwrap(model.localEnd)
        await model.choose(heater)
        XCTAssertEqual(model.selected?.id, fan.id)
        await model.tick(now: end)
        XCTAssertEqual(model.reading?.on, false)
        XCTAssertTrue(model.event?.contains("fan is off") == true)
        await model.choose(heater)
        XCTAssertTrue(model.linked)
        XCTAssertTrue(model.reading?.eco == true)
        XCTAssertEqual(model.reading?.on, true)
        await model.choose(fan)
        XCTAssertEqual(model.reading?.on, false)
        XCTAssertEqual(model.reading?.fanSpeed, 10)
        XCTAssertNil(model.widgetReading(at: Date()))
    }
}
