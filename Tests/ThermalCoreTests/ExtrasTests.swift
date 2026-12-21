import Foundation
import XCTest
@testable import ThermalCore
@testable import DrePilot

final class InMemorySessions: SessionStore {
    func read() throws -> Session? { nil }
    func save(_ session: Session) throws { XCTFail("Unexpected session save") }
    func clear() throws { }
}

final class FixtureService: Transport {
    var device = "unit"
    var heaterIDs = ["unit"]
    var appliances: [Object]?
    var homeEntries: [Object]?
    var model = "DR-HSH006S"
    var state: Object = ["connected": true, "power_switch": true, "mode": "eco", "temperature": 68,
                         "ecolevel": 70, "hvacmode": "heat", "childlock_switch": false]
    var mobile: Object = ["connected": true, "poweron": true, "childlockon": false, "mode": "eco",
                          "tempoffset": 0, "winopenon": false, "winopened": 0, "ptcon": true, "scheon": false,
                          "cooldown": 0, "wrong": 0, "timeroff": ["du": 0], "timeron": ["du": 0]]
    var requests: [URLRequest] = []
    var sent: [Object] = []
    var socketURLs: [URL] = []
    var powerWrites: [Object] = []
    var apply = true
    var status = 200
    var loginStatus = 200
    var listAllowsFan = true
    var mobileSerial: String?
    var throwAfterWrite = false
    var rejectControl = false
    var holdRead: (() async -> Void)?
    var holdWrite: (() async -> Void)?
    var holdHomeWrite: (() async -> Void)?

    func send(_ request: URLRequest) async throws -> (Data, Int) {
        requests.append(request)
        func wrap(_ payload: Any) throws -> (Data, Int) {
            (try JSONSerialization.data(withJSONObject: ["code": 0, "data": payload]), 200)
        }
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.scheme, "https")
        switch url.path {
        case "/api/oauth/login":
            if url.host == "app-api-eu.dreo-tech.com" {
                guard loginStatus == 200 else { return (Data(),loginStatus) }
                return try wrap(["access_token":"example-mobile", "region":"EU"])
            }
            return try wrap(["access_token":"example-open:EU"])
        case "/api/v2/device/list": return try wrap([])
        case "/api/device/list":
            if let appliances { return try wrap(appliances) }
            return try wrap(heaterIDs.map { id in
                ["model": "DR-HSH006S", "deviceSn": id, "config": PreviewHeater(nativeFahrenheit: true).device.config] as Object
            })
        case "/api/device/state":
            if let holdRead { self.holdRead = nil; await holdRead() }
            return status == 200 ? try wrap(state) : (Data(), status)
        case "/api/device/control":
            let fields = try XCTUnwrap((JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? Object)?["desired"] as? Object)
            powerWrites.append(fields)
            if let holdWrite { self.holdWrite = nil; await holdWrite() }
            if rejectControl { return (Data(#"{"code":12345}"#.utf8), 200) }
            if apply { state.merge(fields) { _, fresh in fresh } }
            return try wrap(["accepted": true])
        case "/api/v2/user-device/device/list":
            if let homeEntries { return try wrap(["list": homeEntries]) }
            return try wrap(["list": [["sn":device, "model":model,
                                        "controlsConf":["hshConfig":["isSupportFanLevel":listAllowsFan]]] as Object]])
        case "/api/user-device/device/state":
            var data: Object = ["mixed": mobile.mapValues { ["state": $0] }]
            if let mobileSerial { data["deviceSn"] = mobileSerial }
            return try wrap(data)
        default: XCTFail("Unexpected request"); throw CloudError.badData
        }
    }

    func transmit(_ destination: URL, _ payload: String) async throws {
        socketURLs.append(destination)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(payload.utf8)) as? Object)
        XCTAssertEqual(obj["method"] as? String, "control")
        XCTAssertEqual(obj["devicesn"] as? String, "unit")
        let fields = try XCTUnwrap(obj["params"] as? Object)
        XCTAssertEqual(fields.count, 1)
        sent.append(fields)
        if let holdHomeWrite { self.holdHomeWrite = nil; await holdHomeWrite() }
        if throwAfterWrite { throw URLError(.timedOut) }
        if apply { mobile.merge(fields) { _, fresh in fresh } }
    }
}

@MainActor
final class ExtrasTests: XCTestCase {
    private func setup(_ fake: FixtureService, extra: Bool = false) async -> Controller {
        let model = Controller(service: Cloud(transport: fake), storage: InMemorySessions(),
                               homeAPI: HomeAPI(transport: fake, transmit: fake.transmit), wait: { _ in })
        await model.login(email: "sample@example.invalid", password: "offline-only", remember: false)
        if extra { await model.connectHome(email: "sample@example.invalid", password: "offline-only") }
        return model
    }

    func testDuplicateNamesAreDistinctAndMacTimerPreventsChangingHeaters() async throws {
        let fake = FixtureService()
        fake.heaterIDs = ["unit-1183", "unit-9927"]
        let m = await setup(fake)
        let first = try XCTUnwrap(m.selected)
        let other = try XCTUnwrap(m.devices.first { $0.id != first.id })
        XCTAssertEqual(first.name, other.name)
        XCTAssertNotEqual(m.heaterName(first), m.heaterName(other))
        XCTAssertFalse(m.heaterName(first).contains(first.id))
        m.startMacTimer(30)
        XCTAssertFalse(m.canSwitchHeaters)
        await m.choose(other)
        XCTAssertEqual(m.selected?.id, first.id)
        XCTAssertNotNil(m.localEnd)
        m.cancelMacTimer()
        XCTAssertTrue(m.canSwitchHeaters)
        await m.choose(other)
        XCTAssertEqual(m.currentReading(at: Date())?.device.id, other.id)
        XCTAssertTrue(m.menuTooltip(at: Date()).hasPrefix(m.heaterName(other)))
        await m.send(.power(false), for: first.id)
        XCTAssertTrue(fake.powerWrites.isEmpty)
    }

    func testQuittingClearsMacTimerFromWidgetWithoutSendingCommands() async throws {
        let fake = FixtureService()
        let model = await setup(fake)
        model.startMacTimer(10)
        let snapshot = try XCTUnwrap(model.widgetReading(at: Date()))
        XCTAssertEqual(snapshot.timerSource, .mac)
        XCTAssertNotNil(snapshot.timer)
        XCTAssertTrue(model.timerSummary(at: Date())?.hasPrefix("Mac timer") == true)
        model.prepareForTermination()
        let after = try XCTUnwrap(model.widgetReading(at: Date()))
        XCTAssertNil(after.timer)
        XCTAssertNil(after.timerSource)
        XCTAssertTrue(fake.powerWrites.isEmpty && fake.sent.isEmpty)
    }

    func testConfirmedHeaterTimerSurvivesQuitButNotExpiredData() async throws {
        let fake = FixtureService()
        fake.mobile["timeroff"] = ["du": 60, "ts": Int(Date().timeIntervalSince1970)]
        let model = await setup(fake, extra: true)
        let now = Date()
        let expired = now.addingTimeInterval(46)
        XCTAssertEqual(model.powerStatus(at: now), "Heating")
        XCTAssertEqual(model.powerStatus(at: expired), "Out of date")
        XCTAssertNil(model.currentHome(at: expired))
        XCTAssertNil(model.timerSummary(at: expired))
        XCTAssertNil(model.widgetReading(at: expired)?.timer)
        model.prepareForTermination()
        let snapshot = try XCTUnwrap(model.widgetReading(at: now))
        XCTAssertEqual(snapshot.timerSource, .heater)
        XCTAssertNotNil(snapshot.timerEnd(at: now))
        XCTAssertTrue(model.timerSummary(at: now)?.hasPrefix("Heater timer") == true)
        XCTAssertTrue(fake.powerWrites.isEmpty && fake.sent.isEmpty)
    }

    func testPowerStatusDistinguishesIdleFromConfirmedHeatingAndOffline() async {
        let fake = FixtureService()
        fake.mobile["ptcon"] = false
        let m = await setup(fake, extra: true)
        XCTAssertEqual(m.powerStatus(at: Date()), "On")
        XCTAssertEqual(m.reading?.device.modes.map(\.spokenName), ["Eco", "Heat level 1", "Heat level 2", "Heat level 3", "Fan only"])
        fake.mobile["ptcon"] = true
        await m.refresh()
        XCTAssertEqual(m.powerStatus(at: Date()), "Heating")
        fake.state["connected"] = false
        await m.refresh()
        XCTAssertEqual(m.powerStatus(at: Date()), "Offline")
        XCTAssertNil(m.currentReading(at: Date()))
        XCTAssertNil(m.currentHome(at: Date()))
    }

    func testFineStepsUseAllAndOnlyThe45ReportedNativeTargets() async throws {
        let fake = FixtureService()
        let model = await setup(fake)
        XCTAssertEqual(model.reading?.nativeLimits, 41...85)
        for f in 41...85 {
            await model.send(.nativeTarget(f), for: "unit")
            XCTAssertEqual(fake.powerWrites.last?["ecolevel"] as? Int, f)
            XCTAssertEqual(try XCTUnwrap(model.reading?.preciseTarget), Double(f - 32) * 5 / 9, accuracy: 0.001)
        }
        XCTAssertFalse(model.available(.nativeTarget(40)))
        XCTAssertFalse(model.available(.nativeTarget(86)))
        XCTAssertEqual(fake.powerWrites.count, 45)
        fake.state["mode"] = "h3"
        await model.refresh()
        XCTAssertFalse(model.available(.nativeTarget(75)))
    }

    func testChildLockOperatesInStandbyAndUnlockIsExplicit() async {
        let fake = FixtureService()
        fake.state["power_switch"] = false
        let model = await setup(fake)
        await model.send(.toggle("childlock_switch", true), for: "unit")
        XCTAssertTrue(model.reading?.locked == true)
        XCTAssertFalse(model.available(.power(true)))
        XCTAssertFalse(model.available(.nativeTarget(74)))
        await model.send(.toggle("childlock_switch", false), for: "unit")
        XCTAssertFalse(model.reading?.locked == true)
        XCTAssertTrue(model.available(.power(true)))
        XCTAssertEqual(fake.powerWrites.count, 2)
        XCTAssertTrue(fake.powerWrites.allSatisfy { $0.count == 1 && $0["power_switch"] == nil })
        fake.state["childlock_switch"] = nil
        await model.refresh()
        XCTAssertFalse(model.available(.toggle("childlock_switch", true)))
    }

    func testHomeUsesSeparateRegionScopedLoginAndIsReadOnlyUntilAction() async throws {
        let fake = FixtureService()
        let model = await setup(fake, extra: true)
        XCTAssertTrue(model.linked)
        XCTAssertTrue(fake.sent.isEmpty && fake.powerWrites.isEmpty)
        let requests = Array(fake.requests.suffix(3))
        XCTAssertTrue(requests.allSatisfy { $0.url?.host == "app-api-eu.dreo-tech.com" })
        XCTAssertNil(requests[0].value(forHTTPHeaderField: "Authorization"))
        let data = try XCTUnwrap(requests[0].httpBody)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("offline-only"))
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer example-mobile")
        XCTAssertEqual(requests[2].httpMethod, "GET")
        XCTAssertTrue(requests[2].url?.query?.contains("deviceSn=unit") == true)
        XCTAssertTrue(model.home?.element == true)
        XCTAssertEqual(model.home?.fault, 0)
        XCTAssertEqual(model.home?.detected, false)
        XCTAssertEqual(model.home?.schedule, false)
        XCTAssertEqual(model.home?.cooldown, 0)
        XCTAssertEqual(model.home?.timerOn, 0)
        model.disconnectHome()
        XCTAssertFalse(model.linked)
        XCTAssertTrue(model.signedIn)
        XCTAssertFalse(model.canSend(.window(true)))
    }

    func testRejectsRedirectDifferentSerialDifferentModelAndStateMismatch() async {
        for i in 0...3 {
            let fake = FixtureService()
            if i == 0 { fake.loginStatus = 302 }
            if i == 1 { fake.device = "different" }
            if i == 2 { fake.model = "DR-HSH004S" }
            if i == 3 { fake.mobileSerial = "different" }
            let model = await setup(fake, extra: true)
            XCTAssertFalse(model.linked)
            XCTAssertTrue(model.signedIn)
            XCTAssertNotNil(model.homeError)
            XCTAssertTrue(fake.sent.isEmpty)
            if i == 0 { XCTAssertEqual(fake.requests.count, 5) }
        }
    }

    func testCalibrationWindowAndTimerReadBackWithoutHeatOrPowerWrites() async throws {
        let fake = FixtureService()
        let model = await setup(fake, extra: true)
        XCTAssertFalse(model.canSend(.offset(-5)))
        XCTAssertFalse(model.canSend(.offset(5)))
        await model.sendHome(.offset(-4), for: "unit")
        XCTAssertEqual(model.home?.offset, -4)
        XCTAssertEqual(model.reading?.room, 20)
        await model.sendHome(.window(true), for: "unit")
        XCTAssertEqual(model.home?.window, true)
        XCTAssertFalse(model.canSend(.timer(720)))
        XCTAssertFalse(model.canSend(.timer(-1)))
        await model.sendHome(.timer(30), for: "unit")
        XCTAssertEqual(model.home?.timerOff, 30)
        XCTAssertEqual(try XCTUnwrap(model.home?.offDate).timeIntervalSinceNow, 1800, accuracy: 3)
        XCTAssertFalse(model.canSend(.timer(5)))
        await model.sendHome(.timer(0), for: "unit")
        XCTAssertEqual(model.home?.timerOff, 0)
        XCTAssertEqual(fake.sent.count, 4)
        XCTAssertTrue(fake.powerWrites.isEmpty)
        XCTAssertTrue(fake.socketURLs.allSatisfy { $0.scheme == "wss" && $0.host == "wsb-eu.dreo-tech.com" })
    }

    func testFanRequiresBothModesAndRespectsCapabilityAndLock() async {
        let fake = FixtureService()
        let model = await setup(fake, extra: true)
        XCTAssertFalse(model.canSend(.fan(2)))
        fake.state["hvacmode"] = "fan_only"
        await model.refresh()
        XCTAssertFalse(model.canSend(.fan(3)))
        fake.mobile["mode"] = "coolair"
        await model.refresh()
        // The list advertises speed support, but the current speed is still missing.
        XCTAssertFalse(model.canSend(.fan(1)))
        await model.sendHome(.fan(1), for: "unit")
        XCTAssertTrue(fake.sent.isEmpty)
        fake.mobile["coollevel"] = 2
        await model.refresh()
        XCTAssertFalse(model.canSend(.fan(4)))
        for n in 1...3 {
            await model.sendHome(.fan(n), for: "unit")
            XCTAssertEqual(model.home?.fan, n)
        }
        fake.mobile["childlockon"] = true
        await model.sendHome(.fan(1), for: "unit")
        XCTAssertEqual(fake.sent.count, 3)
        XCTAssertFalse(model.canSend(.window(true)))
        fake.mobile["childlockon"] = false
        fake.listAllowsFan = false
        let second = await setup(fake, extra: true)
        XCTAssertFalse(second.canSend(.fan(1)))
    }

    func testMissingAndStaleFieldsNeverGenerateCommands() async throws {
        let fake = FixtureService()
        fake.mobile["winopenon"] = nil
        fake.mobile["timeroff"] = nil
        let model = await setup(fake, extra: true)
        XCTAssertFalse(model.canSend(.window(true)))
        XCTAssertFalse(model.canSend(.timer(30)))
        XCTAssertFalse(try XCTUnwrap(model.home).permits(.offset(1), reading: XCTUnwrap(model.reading),
                                                         now: Date().addingTimeInterval(60)))
        await model.sendHome(.offset(1), for: "wrong")
        fake.mobile["connected"] = false
        await model.sendHome(.offset(1), for: "unit")
        XCTAssertTrue(fake.sent.isEmpty)
    }

    func testUnconfirmedMobileWritesNeverReplay() async {
        for throwAfterWrite in [false, true] {
            let fake = FixtureService()
            fake.throwAfterWrite = throwAfterWrite
            fake.apply = false
            let model = await setup(fake, extra: true)
            await model.sendHome(.window(true), for: "unit")
            XCTAssertEqual(fake.sent.count, 1)
            XCTAssertEqual(model.notice, CloudError.notConfirmed.errorDescription)
            XCTAssertTrue(fake.powerWrites.isEmpty)
        }
    }

    func testMacTimerOnlySendsOnePowerOffAndNeverReplays() async throws {
        let fake = FixtureService()
        let model = await setup(fake)
        model.startMacTimer(1)
        let deadline = try XCTUnwrap(model.localEnd)
        await model.tick(now: deadline)
        await model.tick(now: deadline.addingTimeInterval(1))
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertEqual(fake.powerWrites.first?["power_switch"] as? Bool, false)
        XCTAssertNil(model.localEnd)
        XCTAssertNotNil(model.event)
    }

    func testMacTimerMissCancellationLogoutAndOfflineDoNotWrite() async throws {
        for i in 0...4 {
            let fake = FixtureService()
            let model = await setup(fake)
            model.startMacTimer(5)
            let deadline = try XCTUnwrap(model.localEnd)
            if i == 0 { model.cancelMacTimer() }
            if i == 1 { model.leave() }
            if i == 2 { fake.status = 500 }
            if i == 3 { fake.state["power_switch"] = false }
            await model.tick(now: deadline.addingTimeInterval(i == 4 ? 61 : 0))
            XCTAssertTrue(fake.powerWrites.isEmpty)
            XCTAssertNil(model.localEnd)
            if i == 4 || i == 2 { XCTAssertNotNil(model.event) }
        }
    }

    func testSimulatedControlsStayInMemory() async throws {
        let fake = FixtureService()
        let model = Controller(service: Cloud(transport: fake), storage: InMemorySessions(),
                               homeAPI: HomeAPI(transport: fake, transmit: fake.transmit))
        model.startPreview()
        XCTAssertGreaterThan(model.samples.count, 40)
        await model.sendHome(.offset(2), for: "preview")
        XCTAssertEqual(model.home?.offset, 2)
        await model.sendHome(.timer(1), for: "preview")
        await model.tick(now: try XCTUnwrap(model.home?.offDate).addingTimeInterval(1))
        XCTAssertEqual(model.reading?.on, false)
        model.clearHistory()
        XCTAssertTrue(model.samples.isEmpty)
        model.leave()
        XCTAssertTrue(fake.requests.isEmpty && fake.sent.isEmpty)
    }

    func testSlowDropDoesNotTriggerAcrossMoreThanFiveMinutes() throws {
        let history = History(deviceID: "testing", demo: true)
        history.clear()
        let start = Date()
        for i in 0...8 {
            let sample = Sample(date: start.addingTimeInterval(Double(i) * 60), room: 22 - Double(i) * 0.25,
                                target: 24, external: nil, heating: true)
            XCTAssertFalse(history.record(sample))
        }
    }
}

extension ExtrasTests {
    func testRealFileSensorHistoryAndBothAlertsUseLocalFixtures() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Room sensor.json")
        try Data(#"{"state":"69.8","attributes":{"unit_of_measurement":"°F"}}"#.utf8).write(to: file)
        let fake = FixtureService()
        let model = Controller(service: Cloud(transport: fake), storage: InMemorySessions(), historyDirectory: directory)
        await model.login(email: "sample@example.invalid", password: "offline-only", remember: false)
        XCTAssertFalse(model.hasSensor)
        XCTAssertNil(model.event)
        await model.attachSensor(source: file.absoluteString, token: "")
        XCTAssertEqual(try XCTUnwrap(model.external), 21, accuracy: 0.01)
        model.windowAlert = true
        model.coldAlert = true
        fake.state["temperature"] = 64
        await model.refresh()
        XCTAssertTrue(model.event?.contains("open window") == true)
        XCTAssertEqual(try XCTUnwrap(model.samples.last?.external), 21, accuracy: 0.01)
        model.disconnectSensor()
        model.event = nil
        fake.state["temperature"] = 41
        await model.refresh()
        XCTAssertTrue(model.event?.contains("5°C") == true)
        XCTAssertNil(model.samples.last?.external)
        model.flushHistory()
        XCTAssertEqual(History(deviceID: "unit", demo: false, directory: directory).samples, model.samples)
        model.clearHistory()
        XCTAssertTrue(History(deviceID: "unit", demo: false, directory: directory).samples.isEmpty)
        XCTAssertTrue(fake.powerWrites.isEmpty && fake.sent.isEmpty)
    }

    func testTimerSessionExpiryWarnsAndNeverQueuesLaterPowerChange() async throws {
        let fake = FixtureService()
        let model = await setup(fake)
        model.startMacTimer(30)
        fake.status = 401
        await model.tick(now: try XCTUnwrap(model.localEnd))
        XCTAssertFalse(model.signedIn)
        XCTAssertNil(model.localEnd)
        XCTAssertTrue(model.notice?.contains("timer cancelled") == true)
        XCTAssertTrue(fake.powerWrites.isEmpty)
    }

    func testHomeDeviceDetectionOnlyAlertsWhenOptedIn() async {
        let fake = FixtureService()
        let model = await setup(fake, extra: true)
        fake.mobile["winopened"] = 1
        await model.refresh()
        XCTAssertNil(model.event)
        model.windowAlert = true
        fake.mobile["winopened"] = 0
        await model.refresh()
        fake.mobile["winopened"] = 1
        await model.refresh()
        XCTAssertTrue(model.event?.contains("open window") == true)
        XCTAssertTrue(fake.powerWrites.isEmpty && fake.sent.isEmpty)
    }
}
