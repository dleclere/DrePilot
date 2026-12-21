import Foundation
import XCTest
@testable import ThermalCore
@testable import DrePilot

@MainActor
final class HomeDiscoveryTests: XCTestCase {
    private func heater(_ id: String = "unit", model: String = "DR-HSH004S") -> Object {
        ["deviceSn": id, "deviceType": "heater", "model": model, "name": id,
         "config": PreviewHeater(nativeFahrenheit: true).device.config]
    }

    private func setup(_ fake: FixtureService, link: Bool = true) async -> Controller {
        if fake.appliances == nil { fake.appliances = [heater()] }
        if fake.homeEntries == nil { fake.homeEntries = [["sn": "unit", "model": "dr-hsh004s"]] }
        let model = Controller(service: Cloud(transport: fake), storage: InMemorySessions(),
                               homeAPI: HomeAPI(transport: fake, transmit: fake.transmit), wait: { _ in })
        await model.login(email: "test@example.invalid", password: "fixture", remember: false)
        if link { await model.connectHome(email: "test@example.invalid", password: "fixture") }
        return model
    }

    func testNonAtomCanDiscoverAndConfirmEachControlWithoutProbing() async throws {
        let fake = FixtureService()
        fake.mobile["coollevel"] = 2
        let m = await setup(fake)
        let reading = try XCTUnwrap(m.currentHome(at: Date()))
        XCTAssertFalse(try XCTUnwrap(m.selected).isAtom)
        XCTAssertTrue(m.menuHeating(at: Date()))
        XCTAssertTrue(reading.hasFan)
        XCTAssertFalse(m.canSend(.fan(3)))
        XCTAssertTrue(m.canSend(.offset(-2)))
        XCTAssertTrue(m.canSend(.window(true)))
        XCTAssertTrue(m.canSend(.timer(5)))
        XCTAssertTrue(fake.sent.isEmpty && fake.powerWrites.isEmpty)
        await m.sendHome(.offset(-2), for: "unit")
        await m.sendHome(.window(true), for: "unit")
        await m.sendHome(.timer(5), for: "unit")
        XCTAssertEqual(m.confirmedTimer(at: Date())?.source, .heater)
        await m.sendHome(.timer(0), for: "unit")
        fake.state["hvacmode"] = "fan_only"
        fake.mobile["mode"] = "coolair"
        await m.refresh()
        await m.sendHome(.fan(3), for: "unit")
        XCTAssertFalse(m.menuHeating(at: Date()))
        XCTAssertEqual(m.home?.fan, 3)
        XCTAssertEqual(m.home?.window, true)
        XCTAssertEqual(m.home?.offset, -2)
        XCTAssertEqual(fake.sent.compactMap { $0.keys.first }, ["tempoffset", "winopenon", "timeroff", "timeroff", "coollevel"])
        XCTAssertTrue(fake.powerWrites.isEmpty)
    }

    func testPartialReadingsDiscoverFeaturesIndependentlyAndWithdrawThemOnRefresh() async throws {
        let fake = FixtureService()
        fake.mobile = ["connected": true, "poweron": true, "ptcon": false, "winopenon": false,
                       "scheon": false, "wifi_rssi": -53, "timeron": ["du": 45]]
        let m = await setup(fake)
        let home = try XCTUnwrap(m.currentHome(at: Date()))
        XCTAssertEqual(home.element, false)
        XCTAssertEqual(home.schedule, false)
        XCTAssertEqual(home.signal, -53)
        XCTAssertEqual(home.timerOn, 45)
        XCTAssertNil(home.timerOff)
        XCTAssertTrue(m.canStartMacTimer)
        XCTAssertFalse(m.canSend(.timer(20)))
        XCTAssertTrue(m.canSend(.window(true)))
        XCTAssertNil(home.offset)
        XCTAssertFalse(home.hasFan)
        XCTAssertFalse(m.menuHeating(at: Date()))
        fake.mobile = ["connected": true, "poweron": true, "ptcon": true, "tempoffset": 0,
                       "timeroff": ["du": 0]]
        await m.refresh()
        XCTAssertTrue(m.menuHeating(at: Date()))
        XCTAssertFalse(m.menuHeating(at: Date().addingTimeInterval(46)))
        XCTAssertTrue(m.canSend(.offset(1)))
        XCTAssertTrue(m.canSend(.timer(20)))
        XCTAssertFalse(m.canStartMacTimer)
        XCTAssertFalse(m.canSend(.window(true)))
        XCTAssertNil(m.home?.window)
        fake.mobile = ["connected": true, "poweron": true]
        await m.refresh()
        XCTAssertTrue(m.linked)
        XCTAssertFalse(m.menuHeating(at: Date()))
        XCTAssertTrue(m.canStartMacTimer)
        XCTAssertNil(m.home?.offset)
        XCTAssertTrue(fake.sent.isEmpty && fake.powerWrites.isEmpty)
    }

    func testExplicitOptOutAndBadValuesNeverEnableWritesOrOrange() async throws {
        for malformed in [false, true] {
            let fake = FixtureService()
            fake.state["hvacmode"] = "fan_only"
            fake.mobile["mode"] = "coolair"
            fake.mobile["coollevel"] = 1
            if malformed {
                fake.mobile["coollevel"] = 1.5
                fake.mobile["tempoffset"] = true
                fake.mobile["timeroff"] = ["du": -1]
                fake.mobile["winopenon"] = 2
                fake.mobile["ptcon"] = "unknown"
            } else {
                fake.homeEntries = [["sn": "unit", "model": "DR-HSH004S", "controlsConf": [
                    "isSupportFanLevel": false, "hshConfig": ["isSupportFanLevel": true, "isSupportTimer": false,
                    "isSupportWindowOpen": false, "isSupportTempOffset": false, "isSupportPtc": false]] as Object]]
            }
            let m = await setup(fake)
            let home = try XCTUnwrap(m.currentHome(at: Date()))
            XCTAssertNil(home.element)
            XCTAssertNil(home.window)
            XCTAssertNil(home.offset)
            XCTAssertNil(home.timerOff)
            XCTAssertFalse(home.hasFan)
            XCTAssertNil(home.projecting(.fan(2), at: Date()).fan)
            for action: HomeAction in [.offset(2), .timer(10), .window(true), .fan(2)] {
                XCTAssertFalse(m.canSend(action))
                await m.sendHome(action, for: "unit")
            }
            XCTAssertTrue(fake.sent.isEmpty && fake.powerWrites.isEmpty)
        }
    }

    func testRecheckLostFeatureBeforeSendingAndRejectStaleDeviceModel() async throws {
        let fake = FixtureService()
        let m = await setup(fake)
        let home = try XCTUnwrap(m.currentHome(at: Date()))
        let other = try XCTUnwrap(Heater(heater(model: "DR-HSH045S")))
        let r = try Reading(fake.state, device: other)
        XCTAssertFalse(home.matches(other))
        XCTAssertFalse(home.permits(.window(true), reading: r))
        XCTAssertTrue(m.canSend(.window(true)))
        fake.mobile["winopenon"] = nil
        await m.sendHome(.window(true), for: "unit")
        XCTAssertNil(m.home?.window)
        XCTAssertTrue(fake.sent.isEmpty)
        fake.mobile["model"] = "DR-HSH045S"
        await m.refresh()
        XCTAssertNil(m.currentHome(at: Date()))
        XCTAssertFalse(m.menuHeating(at: Date()))
        XCTAssertTrue(m.signedIn)
    }

    func testMixedHouseholdRematchesEveryHeaterWithOneHomeLoginAndSkipsFans() async throws {
        let fake = FixtureService()
        fake.appliances = [heater("a"), heater("b", model: "DR-HSH045S"),
                           ["deviceSn": "c", "model": "DR-HTF006S", "deviceType": "fan",
                            "config": PreviewHeater.fan().device.config]]
        fake.homeEntries = [["sn": "a", "model": "DR-HSH004S"], ["sn": "b", "model": "DR-HSH045S"]]
        fake.mobileSerial = "a"
        let m = await setup(fake)
        let a = try XCTUnwrap(m.selected)
        let b = try XCTUnwrap(m.devices.first { $0.id == "b" })
        let fan = try XCTUnwrap(m.devices.first { $0.isFan })
        XCTAssertTrue(m.menuHeating(at: Date()))
        XCTAssertTrue(m.canSend(.window(true)))
        let before = fake.requests.count
        await m.choose(fan)
        XCTAssertNil(m.reportedHome)
        XCTAssertFalse(m.linked)
        await m.connectHome(email: "test@example.invalid", password: "fixture")
        XCTAssertTrue(fake.requests.dropFirst(before).allSatisfy { $0.url?.host?.hasPrefix("open-api-") == true })
        fake.mobileSerial = "b"
        fake.mobile = ["connected": true, "poweron": true, "tempoffset": 0]
        await m.choose(b)
        XCTAssertTrue(m.linked)
        XCTAssertEqual(m.currentHome(at: Date())?.id, "b")
        XCTAssertTrue(m.canSend(.offset(1)))
        XCTAssertFalse(m.canSend(.window(true)))
        XCTAssertFalse(m.menuHeating(at: Date()))
        await m.sendHome(.offset(1), for: "a")
        fake.mobileSerial = "a"
        fake.mobile = ["connected": true, "poweron": true, "ptcon": true]
        await m.choose(a)
        XCTAssertTrue(m.menuHeating(at: Date()))
        XCTAssertNil(m.home?.offset)
        XCTAssertEqual(fake.requests.filter { $0.url?.path == "/api/oauth/login" }.count, 2)
        XCTAssertEqual(fake.requests.filter { $0.url?.path.hasSuffix("/user-device/device/list") == true }.count, 3)
        m.disconnectHome()
        await m.choose(b)
        XCTAssertFalse(m.linked)
        XCTAssertNil(m.reportedHome)
        XCTAssertTrue(fake.sent.isEmpty && fake.powerWrites.isEmpty)
    }

    func testUnknownHeaterModelCanRestoreButConflictingRecordsNeverMatch() async throws {
        let fake = FixtureService()
        fake.appliances = [heater(model: "New-Heater")]
        let entry: Object = ["sn": "unit", "model": "NEW-HEATER"]
        fake.homeEntries = [entry]
        let m = await setup(fake, link: false)
        let token = try Session("fixture-home:EU")
        await m.connectHome(savedToken: token)
        XCTAssertTrue(m.linked && m.menuHeating(at: Date()))
        m.disconnectHome()
        for entries in [[entry, entry], [["sn": "unit", "model": "other"]],
                        [["sn": "unit", "deviceSn": "other", "model": "New-Heater"]]] {
            fake.homeEntries = entries
            await m.connectHome(savedToken: token)
            XCTAssertFalse(m.linked)
            XCTAssertNil(m.currentHome(at: Date()))
            XCTAssertTrue(m.signedIn)
        }
        XCTAssertEqual(fake.requests.filter { $0.url?.path == "/api/user-device/device/state" }.count, 1)
        XCTAssertTrue(fake.sent.isEmpty && fake.powerWrites.isEmpty)
    }

    func testFanHeaterUsesAnAdvertisedRangeAndNeverInfersItFromTheCurrentSpeed() async throws {
        let fake = FixtureService()
        fake.state["hvacmode"] = "fan_only"
        fake.mobile["mode"] = 2
        fake.mobile["coolmode"] = 1
        fake.mobile["coollevel"] = 5
        let m = await setup(fake)
        XCTAssertEqual(m.home?.fan, 5)
        XCTAssertNil(m.home?.fanRange)
        XCTAssertFalse(m.menuHeating(at: Date()))
        XCTAssertFalse(m.canSend(.fan(1)))
        XCTAssertEqual(m.widgetReading(at: Date())?.fan, 5)
        var device = heater()
        var config = try XCTUnwrap(device["config"] as? Object)
        config["fan_entity_config"] = ["speed_range": [1, 12]]
        device["config"] = config
        fake.appliances = [device]
        await m.discover()
        XCTAssertEqual(m.home?.fanRange, 1...12)
        XCTAssertTrue(m.canSend(.fan(12)))
        XCTAssertFalse(m.canSend(.fan(13)))
        await m.sendHome(.fan(12), for: "unit")
        XCTAssertEqual(m.home?.fan, 12)
        XCTAssertEqual(fake.sent.count, 1)
        XCTAssertEqual(fake.sent.first?["coollevel"] as? Int, 12)
    }

    func testDiscoverRechecksConfigurationAndDoesNotReuseOldPermissions() async throws {
        let fake = FixtureService()
        fake.mobile["coollevel"] = 2
        let m = await setup(fake)
        XCTAssertTrue(m.home?.hasFan == true)
        XCTAssertTrue(m.canSend(.timer(120)))
        fake.homeEntries = [["sn": "unit", "model": "DR-HSH004S",
                             "controlsConf": ["timer": ["maxHour": 1],
                                              "hshConfig": ["isSupportFanLevel": false]] as Object]]
        await m.discover()
        XCTAssertEqual(m.home?.hasFan, false)
        XCTAssertEqual(m.home?.timerMinutes, 1...119)
        XCTAssertTrue(m.canSend(.timer(119)))
        XCTAssertFalse(m.canSend(.timer(120)))
        fake.homeEntries = []
        await m.discover()
        XCTAssertFalse(m.linked)
        XCTAssertNil(m.currentHome(at: Date()))
        XCTAssertFalse(m.menuHeating(at: Date()))
        XCTAssertTrue(m.signedIn)
        XCTAssertTrue(fake.sent.isEmpty && fake.powerWrites.isEmpty)
    }
}
