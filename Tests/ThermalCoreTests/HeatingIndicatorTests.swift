import Foundation
import XCTest
@testable import ThermalCore
@testable import DrePilot

@MainActor
final class HeatingIndicatorTests: XCTestCase {
    private func setup(_ fake: FixtureService, home: Bool = true) async -> Controller {
        let model = Controller(service: Cloud(transport: fake), storage: InMemorySessions(),
                               homeAPI: HomeAPI(transport: fake, transmit: fake.transmit), wait: { _ in })
        await model.login(email: "sample@example.invalid", password: "offline-only", remember: false)
        if home { await model.connectHome(email: "sample@example.invalid", password: "offline-only") }
        return model
    }

    func testConfirmedHeatRequiresAllSignalsAndFreshReading() async {
        let fake = FixtureService()
        let model = await setup(fake)
        XCTAssertTrue(model.menuHeating(at: Date()))

        fake.mobile["ptcon"] = false
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))
        fake.mobile["ptcon"] = true
        fake.mobile["cooldown"] = 1
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))
        fake.mobile["cooldown"] = 0
        fake.mobile["wrong"] = 1
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))
        fake.mobile["wrong"] = 0
        await model.refresh()
        XCTAssertTrue(model.menuHeating(at: Date()))
        XCTAssertFalse(model.menuHeating(at: Date().addingTimeInterval(46)))
    }

    func testEcoUsesElementReportEvenWhenTemperatureSuggestsOtherwise() async {
        let fake = FixtureService()
        fake.mobile["ptcon"] = false
        let model = await setup(fake)
        XCTAssertFalse(model.menuHeating(at: Date()))
        fake.mobile["ptcon"] = true
        fake.state["temperature"] = 73
        await model.refresh()
        XCTAssertTrue(model.menuHeating(at: Date()))
    }

    func testOfflineFailedAndSignedOutAreNotHeating() async {
        let fake = FixtureService()
        let model = await setup(fake)
        fake.mobile["connected"] = false
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))

        fake.mobile["connected"] = true
        await model.refresh()
        XCTAssertTrue(model.menuHeating(at: Date()))
        fake.status = 503
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))

        fake.status = 200
        await model.refresh()
        XCTAssertTrue(model.menuHeating(at: Date()))
        model.leave()
        XCTAssertFalse(model.menuHeating(at: Date()))
    }

    func testFanStandbyAndMissingElementReport() async {
        let fake = FixtureService()
        let model = await setup(fake)
        fake.state["hvacmode"] = "fan_only"
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))
        fake.state["hvacmode"] = "heat"
        fake.state["power_switch"] = false
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))
        fake.state["power_switch"] = true
        fake.mobile["mode"] = "coolair"
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))
        fake.mobile["mode"] = "eco"
        fake.mobile.removeValue(forKey: "ptcon")
        await model.refresh()
        XCTAssertFalse(model.menuHeating(at: Date()))
    }

    func testMissingHomeLinkAndPreviewAreNotHeating() async {
        let fake = FixtureService()
        let model = await setup(fake, home: false)
        XCTAssertFalse(model.menuHeating(at: Date()))

        let preview = Controller(storage: InMemorySessions())
        preview.startPreview()
        XCTAssertTrue(preview.reportedHome?.element == true)
        XCTAssertFalse(preview.menuHeating(at: Date()))
    }
}
