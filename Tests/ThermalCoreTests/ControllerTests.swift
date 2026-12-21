import XCTest
import Foundation
@testable import ThermalCore
@testable import DrePilot

private final class MemoryStore: SessionStore {
    var value: Session?
    var accesses = 0
    func read() throws -> Session? { accesses += 1; return value }
    func save(_ session: Session) throws { accesses += 1; value = session }
    func clear() throws { accesses += 1; value = nil }
}

// Drives the actual cloud request builder and UI controller, without URLSession.
private final class FakeDreo: Transport {
    var requests: [URLRequest] = []
    var fields: Object = ["power_switch": true, "connected": true, "ecolevel": 20,
                          "temperature": 19.1, "hvacmode": "heat", "mode": "eco"]
    var readStatus = 200
    var failCommand = false
    var applyCommand = true
    var writes: [URLRequest] { requests.filter { $0.url?.path == "/api/device/control" } }
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        func success(_ data: Any) throws -> (Data, Int) {
            (try JSONSerialization.data(withJSONObject: ["code": 0, "data": data]), 200)
        }
        switch request.url?.path {
        case "/api/oauth/login": return try success(["access_token": "example:EU"])
        case "/api/v2/device/list": return try success([])
        case "/api/device/list":
            return try success([["deviceSn": "heater-1", "model": "DR-HSH006S", "deviceType": "heater",
                                 "config": PreviewHeater().device.config] as Object])
        case "/api/device/state":
            if readStatus != 200 { return (Data(), readStatus) }
            return try success(fields)
        case "/api/device/control":
            if failCommand { throw URLError(.timedOut) }
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? Object)
            XCTAssertEqual(body["devicesn"] as? String, "heater-1")
            XCTAssertEqual(request.httpMethod, "POST")
            let changes = try XCTUnwrap(body["desired"] as? Object)
            if applyCommand { fields.merge(changes) { _, new in new } }
            return try success(["accepted": true, "desired": changes] as Object)
        default: XCTFail("Unexpected endpoint"); throw CloudError.network
        }
    }
}

@MainActor
final class ControllerTests: XCTestCase {
    private func connect(_ service: FakeDreo, _ store: MemoryStore = MemoryStore(), remember: Bool = false) async -> Controller {
        let controller = Controller(service: Cloud(transport: service), storage: store, wait: { _ in })
        await controller.login(email: "sample@example.invalid", password: "test-only", remember: remember)
        return controller
    }

    func testLoginIsReadOnlyAndChangesComeFromReadback() async throws {
        let transport = FakeDreo()
        let model = await connect(transport)
        XCTAssertEqual(transport.requests.map { $0.url?.path }, ["/api/oauth/login", "/api/device/list", "/api/v2/device/list", "/api/device/state"])
        XCTAssertEqual(transport.requests.last?.url?.host, "open-api-eu.dreo-tech.com")
        XCTAssertEqual(model.reading?.target, 20)
        await model.send(.target(23), for: "different-device")
        XCTAssertTrue(transport.writes.isEmpty)
        await model.send(.target(23), for: "heater-1")
        XCTAssertEqual(transport.writes.count, 1)
        XCTAssertEqual(model.reading?.target, 23)
        XCTAssertNil(model.notice)
        await model.send(.mode("h3"), for: "heater-1")
        XCTAssertEqual(model.reading?.modeName, "H3")
        XCTAssertFalse(model.available(.target(22)))
        await model.send(.power(false), for: "heater-1")
        XCTAssertEqual(model.reading?.on, false)
        XCTAssertFalse(model.available(.mode("eco")))
        XCTAssertEqual(transport.writes.count, 3)
    }

    func testAcceptedButUnchangedDoesNotClaimSuccessOrReplay() async {
        let transport = FakeDreo()
        transport.applyCommand = false
        let model = await connect(transport)
        await model.send(.power(false), for: "heater-1")
        XCTAssertEqual(transport.writes.count, 1)
        XCTAssertEqual(model.reading?.on, true)
        XCTAssertEqual(model.notice, CloudError.notConfirmed.errorDescription)
        XCTAssertEqual(transport.requests.filter { $0.url?.path == "/api/device/state" }.count, 4)
    }

    func testTimedOutWriteIsNeverReplayedAndNeedsRefresh() async {
        let transport = FakeDreo()
        let model = await connect(transport)
        transport.failCommand = true
        await model.send(.power(false), for: "heater-1")
        XCTAssertEqual(transport.writes.count, 1)
        XCTAssertTrue(model.failedRead)
        XCTAssertFalse(model.available(.power(false)))
        await model.refresh()
        XCTAssertTrue(model.available(.power(false)))
        XCTAssertEqual(transport.writes.count, 1)
    }

    func testChangedSettingsBlockPowerOn() async {
        let service = FakeDreo()
        service.fields["power_switch"] = false
        let model = await connect(service)
        service.fields["ecolevel"] = 26
        await model.send(.power(true), for: "heater-1")
        XCTAssertTrue(service.writes.isEmpty)
        XCTAssertEqual(model.reading?.target, 26)
        XCTAssertEqual(model.notice, CloudError.changed.errorDescription)
        await model.send(.power(true), for: "heater-1")
        XCTAssertEqual(service.writes.count, 1)
        XCTAssertEqual(model.reading?.on, true)
    }

    func testSessionOptInRestorationAndExpiry() async {
        let transport = FakeDreo()
        let store = MemoryStore()
        _ = await connect(transport, store)
        XCTAssertNil(store.value)
        _ = await connect(transport, store, remember: true)
        XCTAssertNotNil(store.value)
        let restored = Controller(service: Cloud(transport: transport), storage: store)
        await restored.restore()
        XCTAssertEqual(restored.reading?.target, 20)
        transport.readStatus = 401
        await restored.refresh()
        XCTAssertFalse(restored.signedIn)
        XCTAssertNil(store.value)
        XCTAssertNil(restored.reading)
        XCTAssertTrue(transport.writes.isEmpty)
    }

    func testOfflinePreviewCannotHitNetworkOrStore() async throws {
        let transport = FakeDreo()
        let store = MemoryStore()
        let model = Controller(service: Cloud(transport: transport), storage: store)
        model.startPreview()
        await model.send(.mode("fan_only"), for: "preview")
        XCTAssertEqual(model.reading?.modeName, "Fan only")
        await model.send(.mode("eco"), for: "preview")
        await model.send(.target(22), for: "preview")
        XCTAssertEqual(model.reading?.target, 22)
        await model.send(.toggle("mute_switch", true), for: "preview")
        XCTAssertTrue(try XCTUnwrap(model.reading?.extras.first { $0.id == "mute_switch" }?.value))
        model.leave()
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(store.accesses, 0)
    }

    func testTooltipUsesDeviceAndStateWithoutLeakingDemoOrStaleReadings() async throws {
        let transport = FakeDreo()
        let model = await connect(transport)
        let r = try XCTUnwrap(model.reported)
        XCTAssertEqual(model.menuTooltip(at: r.time), "\(r.device.name) · Eco")
        XCTAssertEqual(model.menuTooltip(at: r.time.addingTimeInterval(46)), "\(r.device.name) · Reading out of date")
        transport.fields["connected"] = false
        await model.refresh()
        XCTAssertEqual(model.menuTooltip(at: Date()), "\(r.device.name) · Offline")
        model.leave()
        XCTAssertEqual(model.menuTooltip(at: Date()), "DrePilot controls")
        model.startPreview()
        XCTAssertEqual(model.menuTooltip(at: Date()), "Offline preview")
        XCTAssertTrue(transport.writes.isEmpty)
    }

    func testPreviewDisplayChangesAreDiscardedOnExit() {
        let model = Controller()
        model.startPreview()
        model.showMenuTemperature = true
        model.glow = true
        model.leave()
        XCTAssertFalse(model.showMenuTemperature)
        XCTAssertFalse(model.glow)
    }

    func testMenuTemperatureIsOptionalAndUsesFreshReportedRoomOnly() async throws {
        let transport = FakeDreo()
        let model = await connect(transport)
        let time = try XCTUnwrap(model.reported?.time)
        XCTAssertNil(model.menuTemperature)
        model.showMenuTemperature = true
        XCTAssertEqual(model.menuTemperature, degrees(19.1))
        XCTAssertNil(model.currentRoom(at: time.addingTimeInterval(46)))
        XCTAssertNil(model.currentRoom(at: time.addingTimeInterval(-1)))
        transport.readStatus = 503
        await model.refresh()
        XCTAssertNil(model.menuTemperature)
        XCTAssertFalse(model.canAdjust(by: 1))
        transport.readStatus = 200
        transport.fields["connected"] = false
        await model.refresh()
        XCTAssertEqual(model.menuStatus, "Offline")
        XCTAssertNil(model.menuTemperature)
        model.leave()
        XCTAssertNil(model.menuTemperature)
        XCTAssertTrue(transport.writes.isEmpty)
    }

    func testPreviewNeverPublishesSimulatedDegreesInTheMacMenuBar() async {
        let model = Controller()
        model.startPreview()
        model.showMenuTemperature = true
        XCTAssertNotNil(model.currentRoom(at: Date()))
        XCTAssertNil(model.menuTemperature)
        XCTAssertTrue(model.canAdjust(by: 1))
        let native = model.reading?.nativeTarget
        model.adjust(by: 1, for: "preview")
        XCTAssertEqual(model.reading?.nativeTarget, native.map { $0 + 1 })
        model.request(.power(false), for: "preview")
        XCTAssertEqual(model.menuStatus, "Standby")
        XCTAssertFalse(model.canAdjust(by: -1))
        model.leave()
        XCTAssertNil(model.currentRoom(at: Date()))
    }

    func testMenuAndDashboardShareDeviceLimitsAndPendingPowerStatus() async {
        let transport = FakeDreo()
        let model = await connect(transport)
        XCTAssertFalse(model.canAdjust(by: 2))
        XCTAssertTrue(model.canAdjust(by: -1))
        model.request(.power(false), for: "heater-1")
        XCTAssertEqual(model.menuStatus, "Turning off…")
        XCTAssertEqual(model.reported?.on, true)
        XCTAssertFalse(model.canAdjust(by: 1))
        await model.finishSync()
        XCTAssertEqual(model.menuStatus, "Standby")
        XCTAssertEqual(transport.writes.count, 1)
    }

    func testMenuModeProjectsThenRollsBackWhenReadbackDoesNotConfirm() async throws {
        let transport = FakeDreo()
        transport.applyCommand = false
        let model = await connect(transport)
        let reported = try XCTUnwrap(model.reported)
        XCTAssertTrue(model.available(.mode("h3")))
        model.request(.mode("h3"), for: "heater-1")
        XCTAssertEqual(model.menuStatus, "Switching to H3…")
        XCTAssertEqual(model.menuTooltip(at: Date()), "\(reported.device.name) · Switching to H3…")
        XCTAssertEqual(model.reported?.modeName, "Eco")
        await model.finishSync()
        XCTAssertEqual(model.menuStatus, "Eco")
        XCTAssertEqual(model.menuTooltip(at: Date()), "\(reported.device.name) · Eco")
        XCTAssertEqual(model.notice, CloudError.notConfirmed.errorDescription)
        XCTAssertEqual(transport.writes.count, 1)
    }

    func testWidgetPublishesOnlyConfirmedDataForTheSelectedHeater() async throws {
        let transport = FakeDreo()
        let model = await connect(transport)
        let first = try XCTUnwrap(model.widgetReading(at: Date()))
        XCTAssertEqual(first.room, 19.1)
        XCTAssertEqual(first.target, 20)
        XCTAssertEqual(first.mode, "Eco")
        XCTAssertNil(first.fan)
        model.request(.mode("h3"), for: "heater-1")
        XCTAssertEqual(model.reading?.modeName, "H3")
        XCTAssertEqual(model.widgetReading(at: Date())?.mode, "Eco")
        await model.finishSync()
        let changed = try XCTUnwrap(model.widgetReading(at: Date()))
        XCTAssertEqual(changed.mode, "H3")
        XCTAssertNil(changed.target)
        XCTAssertNil(model.widgetReading(at: changed.date.addingTimeInterval(46))?.room)
        transport.fields["connected"] = false
        await model.refresh()
        let offline = try XCTUnwrap(model.widgetReading(at: Date()))
        XCTAssertEqual(offline.status, .offline)
        XCTAssertNil(offline.room)
        XCTAssertTrue(offline.history.isEmpty)
        model.leave()
        XCTAssertNil(model.widgetReading(at: Date()))
        model.startPreview()
        XCTAssertNil(model.widgetReading(at: Date()))
    }

    func testUnknownUnitsOrOfflineStateCannotSetTarget() throws {
        let device = try XCTUnwrap(Heater(["deviceType": "heater", "deviceSn": "unit-test"]))
        let data: Object = ["power_switch": true, "connected": true, "mode": "eco", "ecolevel": 21]
        let reading = try Reading(data, device: device)
        XCTAssertNil(reading.limits)
        XCTAssertThrowsError(try reading.change(.target(22)))
        let offline = try Reading(["power_switch": false, "connected": false], device: device)
        XCTAssertThrowsError(try offline.change(.power(true)))
        XCTAssertThrowsError(try Reading(["deviceSn": "another-device"], device: device))
    }
}
