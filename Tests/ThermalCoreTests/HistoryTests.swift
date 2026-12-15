import Foundation
import XCTest
@testable import ThermalCore

final class HistoryTests: XCTestCase {
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func sample(_ minute: Double, room: Double, heating: Bool = true,
                        from start: Date, target: Double? = 20, external: Double? = 8) -> Sample {
        Sample(date: start.addingTimeInterval(minute * 60), room: room, target: target,
               external: external, heating: heating)
    }

    func testMigratedHistoryStaysClearedAfterRelaunch() throws {
        let base = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: base) }
        let old = base.appendingPathComponent("Hearth")
        let current = base.appendingPathComponent("DrePilot")
        let original = History(deviceID: "test", demo: false, directory: old)
        _ = original.record(sample(0, room: 19.5, from: Date()))
        original.flush()
        func launch() -> History {
            History(deviceID: "test", demo: false, directory: current, legacyDirectory: old)
        }
        let upgraded = launch()
        XCTAssertEqual(upgraded.samples.map(\.room), [19.5])
        upgraded.clear()
        XCTAssertTrue(launch().samples.isEmpty)
    }

    func testDetectsTwoDegreeDropAcrossContinuousHeating() throws {
        let history = History(deviceID: "heater-1", demo: false, directory: try temporaryDirectory())
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertFalse(history.record(sample(0, room: 20, from: start)))
        XCTAssertFalse(history.record(sample(1, room: 19.2, from: start)))
        XCTAssertTrue(history.record(sample(3, room: 17.9, from: start)))
        XCTAssertFalse(history.record(sample(4, room: 17.5, from: start)))
    }

    func testRequiresHeatingThroughoutAndRejectsLongSamplingGap() throws {
        let directory = try temporaryDirectory()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let interrupted = History(deviceID: "interrupted", demo: false, directory: directory)
        _ = interrupted.record(sample(0, room: 20, from: start))
        _ = interrupted.record(sample(1, room: 19.5, heating: false, from: start))
        XCTAssertFalse(interrupted.record(sample(2, room: 17.8, from: start)))

        let gap = History(deviceID: "gap", demo: false, directory: directory)
        _ = gap.record(sample(0, room: 20, from: start))
        XCTAssertFalse(gap.record(sample(3, room: 17.8, from: start)))
    }

    func testAlertCooldownIsTwentyMinutes() throws {
        let history = History(deviceID: "heater-2", demo: false, directory: try temporaryDirectory())
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        _ = history.record(sample(0, room: 20, from: start))
        XCTAssertTrue(history.record(sample(2, room: 17.9, from: start)))
        for minute in stride(from: 4.0, through: 22.0, by: 2.0) {
            XCTAssertFalse(history.record(sample(minute, room: 17.9, from: start)), "unexpected alert at minute \(minute)")
        }
        XCTAssertTrue(history.record(sample(23, room: 15.8, from: start)), "expected alert after cooldown")
    }

    func testPersistenceRetentionClearAndDeviceIsolation() throws {
        let directory = try temporaryDirectory()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let first = History(deviceID: "device/a", demo: false, directory: directory)
        _ = first.record(sample(0, room: 19.5, from: start, target: 21, external: 6))
        let restored = History(deviceID: "device/a", demo: false, directory: directory)
        XCTAssertEqual(restored.samples, first.samples)
        XCTAssertEqual(restored.samples.first?.target, 21)
        XCTAssertTrue(History(deviceID: "device/b", demo: false, directory: directory).samples.isEmpty)

        _ = restored.record(sample(8 * 24 * 60, room: 18, from: start))
        XCTAssertEqual(restored.samples.count, 1)
        restored.clear()
        XCTAssertTrue(restored.samples.isEmpty)
        XCTAssertTrue(History(deviceID: "device/a", demo: false, directory: directory).samples.isEmpty)
    }

    func testDemoIsRealisticAndNeverTouchesStorage() throws {
        let directory = try temporaryDirectory()
        let history = History(deviceID: "demo-device", demo: true, directory: directory)
        XCTAssertEqual(history.samples.count, 49)
        XCTAssertGreaterThanOrEqual(history.samples.last!.date.timeIntervalSince(history.samples.first!.date), 23 * 60 * 60)
        _ = history.record(Sample(date: Date(), room: 19, target: 20, external: 8, heating: true))
        history.clear()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
    }
}
