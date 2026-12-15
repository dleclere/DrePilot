import Foundation
import XCTest
@testable import ThermalCore
@testable import DrePilot

/// Suspends the injected transport at a known point so assertions do not depend
/// on the machine or network being slow enough to show a pending edit.
@MainActor
private final class Pause {
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    func stop() async {
        guard !released else { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func reached(file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(2)
        while continuation == nil && Date() < deadline { await Task.yield() }
        XCTAssertNotNil(continuation, "Expected transport to suspend", file: file, line: line)
    }
    func resume() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

@MainActor
final class OptimisticTests: XCTestCase {
    private func connect(_ fake: FixtureService, home: Bool = false, directory: URL? = nil) async -> Controller {
        fake.state["mute_switch"] = false
        let model = Controller(service: Cloud(transport: fake), storage: InMemorySessions(),
                               homeAPI: HomeAPI(transport: fake, transmit: fake.transmit),
                               historyDirectory: directory, wait: { _ in })
        await model.login(email: "user@example.invalid", password: "test-only", remember: false)
        if home { await model.connectHome(email: "user@example.invalid", password: "test-only") }
        return model
    }

    func testBurstIsImmediateAndSendsOnlyFinalTarget() async {
        let fake = FixtureService()
        let model = await connect(fake)
        for i in 1...8 {
            model.adjust(by: 1, for: "unit")
            XCTAssertEqual(model.reading?.nativeTarget, 70 + i)
            XCTAssertTrue(model.available(.mode("h2")))
            XCTAssertEqual(model.reported?.nativeTarget, 70)
        }
        model.adjust(by: -1, for: "unit")
        XCTAssertTrue(model.syncing)
        XCTAssertFalse(model.busy)
        XCTAssertTrue(fake.powerWrites.isEmpty)
        await model.finishSync()
        XCTAssertEqual(fake.powerWrites.compactMap { $0["ecolevel"] as? Int }, [77])
        XCTAssertEqual(model.reading?.nativeTarget, 77)
        XCTAssertFalse(model.syncing)
        model.adjust(by: -1, for: "unit")
        model.adjust(by: 1, for: "unit")
        await model.finishSync()
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertNil(model.notice)
    }

    func testInFlightConfirmationNeverClobbersMoreRecentTargetOrToggle() async {
        let fake = FixtureService()
        let model = await connect(fake)
        let first = Pause(), second = Pause()
        fake.holdWrite = { await first.stop() }
        model.adjust(by: 1, for: "unit")
        await first.reached()
        model.adjust(by: 1, for: "unit")
        model.adjust(by: 1, for: "unit")
        model.request(.toggle("mute_switch", true), for: "unit")
        XCTAssertEqual(model.reading?.nativeTarget, 73)
        XCTAssertEqual(model.reading?.extras.first { $0.id == "mute_switch" }?.value, true)
        fake.holdWrite = { await second.stop() }
        first.resume()
        await second.reached()
        XCTAssertEqual(model.reported?.nativeTarget, 71)
        XCTAssertEqual(model.reading?.nativeTarget, 73)
        XCTAssertEqual(model.reading?.extras.first { $0.id == "mute_switch" }?.value, true)
        second.resume()
        await model.finishSync()
        XCTAssertEqual(fake.powerWrites.compactMap { $0["ecolevel"] as? Int }, [71,73])
        XCTAssertEqual(fake.powerWrites.count, 3)
        XCTAssertEqual(model.reported?.extras.first { $0.id == "mute_switch" }?.value, true)
        XCTAssertNil(model.notice)
    }

    func testRefreshDoesNotBlockClicksOrRaceTheWrite() async {
        let fake = FixtureService()
        let model = await connect(fake)
        let poll = Pause()
        fake.holdRead = { await poll.stop() }
        let refresh = Task { await model.refresh() }
        await poll.reached()
        XCTAssertTrue(model.refreshing)
        model.request(.mode("h2"), for: "unit")
        XCTAssertEqual(model.reading?.modeID, "h2")
        XCTAssertEqual(model.reported?.modeID, "eco")
        XCTAssertTrue(fake.powerWrites.isEmpty)
        poll.resume()
        await refresh.value
        await model.finishSync()
        XCTAssertEqual(model.reading?.modeID, "h2")
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertNil(model.notice)
    }

    func testFailedWriteRollsBackToLastReportedValueWithoutInventingHistory() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = FixtureService()
        let model = await connect(fake, directory: folder)
        let original = model.samples
        fake.apply = false
        model.request(.nativeTarget(77), for: "unit")
        XCTAssertEqual(model.reading?.nativeTarget, 77)
        XCTAssertEqual(model.samples, original)
        fake.state["ecolevel"] = 68
        await model.finishSync()
        XCTAssertEqual(model.reading?.nativeTarget, 68)
        XCTAssertEqual(model.reported?.nativeTarget, 68)
        XCTAssertFalse(model.samples.contains { $0.target == 25 })
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertEqual(model.notice, CloudError.notConfirmed.errorDescription)
        XCTAssertFalse(model.syncing)
    }

    func testOlderFailedTargetDoesNotRollBackNewerChoice() async {
        let fake = FixtureService()
        let model = await connect(fake)
        let first = Pause(), second = Pause()
        fake.apply = false
        fake.holdWrite = { await first.stop() }
        model.adjust(by: 1, for: "unit")
        await first.reached()
        model.adjust(by: 1, for: "unit")
        fake.holdWrite = { await second.stop() }
        first.resume()
        await second.reached()
        XCTAssertEqual(model.reading?.nativeTarget, 72)
        XCTAssertEqual(model.reported?.nativeTarget, 70)
        fake.apply = true
        second.resume()
        await model.finishSync()
        XCTAssertEqual(model.reading?.nativeTarget, 72)
        XCTAssertNil(model.notice)
        XCTAssertEqual(fake.powerWrites.count, 2)
    }

    func testFailedModeDoesNotSendDependentTarget() async {
        let fake = FixtureService()
        fake.state["mode"] = "h2"
        fake.apply = false
        let model = await connect(fake)
        model.request(.mode("eco"), for: "unit")
        model.adjust(by: 1, for: "unit")
        XCTAssertTrue(model.reading?.eco == true)
        XCTAssertEqual(model.reading?.nativeTarget, 71)
        await model.finishSync()
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertEqual(model.reading?.modeID, "h2")
        XCTAssertEqual(model.reading?.nativeTarget, 70)
        XCTAssertNotNil(model.notice)
    }

    func testPowerOffCancelsUnsentHeatChangesAndDoesNotFakeTimerCompletion() async {
        let fake = FixtureService()
        let model = await connect(fake)
        model.startMacTimer(15)
        model.adjust(by: 1, for: "unit")
        model.request(.mode("h3"), for: "unit")
        model.request(.power(false), for: "unit")
        XCTAssertEqual(model.reading?.on, false)
        XCTAssertEqual(model.reported?.on, true)
        XCTAssertTrue(model.changingPower)
        XCTAssertNotNil(model.localEnd)
        await model.finishSync()
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertEqual(fake.powerWrites.first?["power_switch"] as? Bool, false)
        XCTAssertNil(model.localEnd)
        XCTAssertFalse(model.changingPower)
    }

    func testOffDuringPowerOnRecheckCancelsStart() async {
        let fake = FixtureService()
        fake.state["power_switch"] = false
        let model = await connect(fake)
        let preflight = Pause()
        fake.holdRead = { await preflight.stop() }
        model.request(.power(true), for: "unit")
        await preflight.reached()
        XCTAssertEqual(model.reading?.on, true)
        model.request(.power(false), for: "unit")
        XCTAssertEqual(model.reading?.on, false)
        preflight.resume()
        await model.finishSync()
        XCTAssertTrue(fake.powerWrites.isEmpty)
        XCTAssertEqual(model.reading?.on, false)
    }

    func testHomeControlsImmediatelyProjectAndRollBackOnTimeout() async {
        let fake = FixtureService()
        let model = await connect(fake, home: true)
        fake.throwAfterWrite = true
        model.requestHome(.window(true), for: "unit")
        XCTAssertEqual(model.home?.window, true)
        XCTAssertEqual(model.reportedHome?.window, false)
        XCTAssertTrue(model.available(.mode("h2")))
        await model.finishSync()
        XCTAssertEqual(model.home?.window, false)
        XCTAssertEqual(fake.sent.count, 1)
        XCTAssertEqual(model.notice, CloudError.notConfirmed.errorDescription)
        XCTAssertTrue(model.signedIn)
    }

    func testHomeTimerCanBeCancelledWhileStartIsInFlight() async {
        let fake = FixtureService()
        let model = await connect(fake, home: true)
        let pause = Pause()
        fake.holdHomeWrite = { await pause.stop() }
        model.requestHome(.timer(15), for: "unit")
        await pause.reached()
        XCTAssertEqual(model.home?.timerOff, 15)
        XCTAssertEqual(model.reportedHome?.timerOff, 0)
        XCTAssertEqual(model.timerSummary(at: Date()), "Setting heater timer…")
        XCTAssertNil(model.widgetReading(at: Date())?.timer)
        model.requestHome(.timer(0), for: "unit")
        XCTAssertTrue(model.changingTimer)
        XCTAssertEqual(model.timerSummary(at: Date()), "Cancelling heater timer…")
        XCTAssertEqual(model.home?.timerOff, 0)
        pause.resume()
        await model.finishSync()
        XCTAssertEqual(model.home?.timerOff, 0)
        XCTAssertEqual(fake.sent.compactMap { ($0["timeroff"] as? Object)?["du"] as? Int }, [15,0])
        XCTAssertFalse(model.changingTimer)
    }

    func testSignOutDiscardsQueuedRequestsAndLateReadbacks() async {
        let fake = FixtureService()
        let model = await connect(fake)
        let gate = Pause()
        fake.holdWrite = { await gate.stop() }
        model.request(.mode("h2"), for: "unit")
        await gate.reached()
        model.request(.mode("h3"), for: "unit")
        model.leave()
        gate.resume()
        await Task.yield()
        XCTAssertNil(model.reading)
        XCTAssertFalse(model.syncing)
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertFalse(model.signedIn)
    }

    func testNestedSnapshotAndHomeFanModeProjection() throws {
        let preview = PreviewHeater(nativeFahrenheit: true)
        let r = try Reading(["state": ["connected":true,"power_switch":true,"mode":"eco",
                                       "temperature":66,"ecolevel":70] as Object], device: preview.device)
        XCTAssertEqual(r.projecting(.nativeTarget(75)).nativeTarget, 75)
        let fan = r.projecting(.mode("fan_only"))
        let home = HomeState.simulated(r).projecting(.mode("fan_only"), reading: fan)
        XCTAssertTrue(home.permits(.fan(3), reading: fan))
        XCTAssertEqual(home.power, true)
        XCTAssertEqual(home.element, true)
    }
}

extension OptimisticTests {
    func testExplicitRejectionRestoresSwitchAndLeavesControlsAvailable() async {
        let fake = FixtureService()
        let model = await connect(fake)
        fake.rejectControl = true
        model.request(.toggle("mute_switch", true), for: "unit")
        XCTAssertEqual(model.reading?.extras.first { $0.id == "mute_switch" }?.value, true)
        await model.finishSync()
        XCTAssertEqual(model.reading?.extras.first { $0.id == "mute_switch" }?.value, false)
        XCTAssertTrue(model.available(.nativeTarget(73)))
        XCTAssertEqual(model.notice, CloudError.rejected(12345).errorDescription)
        XCTAssertEqual(fake.powerWrites.count, 1)
    }

    func testPowerOffClickDuringTimerRefreshProducesOneConfirmedOff() async throws {
        let fake = FixtureService()
        let model = await connect(fake)
        model.startMacTimer(15)
        let deadline = try XCTUnwrap(model.localEnd)
        let pause = Pause()
        fake.holdRead = { await pause.stop() }
        let tick = Task { await model.tick(now: deadline) }
        await pause.reached()
        model.request(.power(false), for: "unit")
        XCTAssertFalse(model.available(.power(true)))
        pause.resume()
        await tick.value
        await model.finishSync()
        XCTAssertEqual(model.reported?.on, false)
        XCTAssertEqual(fake.powerWrites.count, 1)
        XCTAssertTrue(model.event?.contains("reports the heater is off") == true)
    }
}
