import Foundation
import XCTest
@testable import DrePilot

final class WidgetReadingTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    private func reading(status: WidgetReading.Status = .on, timer: Date? = nil,
                         room: Double? = 19.5) -> WidgetReading {
        WidgetReading(name: "Study", date: date, status: status, room: room,
                      mode: "heat", target: 21, fan: 2, timer: timer,
                      history: [.init(date: date.addingTimeInterval(-60), room: 19)])
    }

    func testFreshnessAndTimelineBoundaries() {
        let end = date.addingTimeInterval(60)
        let value = reading(timer: end)
        let expiry = date.addingTimeInterval(WidgetReading.lifetime)
        XCTAssertEqual(value.expires, expiry)
        XCTAssertFalse(value.isFresh(at: date.addingTimeInterval(-1)))
        XCTAssertTrue(value.isFresh(at: date))
        XCTAssertTrue(value.isFresh(at: expiry.addingTimeInterval(-1)))
        XCTAssertFalse(value.isFresh(at: expiry))
        XCTAssertEqual(value.timelineDates(from: date), [date, end, expiry])
        XCTAssertEqual(value.timelineDates(from: end), [end, expiry])
        XCTAssertEqual(value.timelineDates(from: expiry), [expiry])
        let before = date.addingTimeInterval(-1)
        XCTAssertEqual(value.timelineDates(from: before), [before])
        XCTAssertEqual(reading(timer: expiry).timelineDates(from: date), [date, expiry])
        XCTAssertEqual(reading(timer: expiry.addingTimeInterval(1)).timelineDates(from: date), [date, expiry])
    }

    func testTimerRequiresFreshOnReadingAndFutureEnd() {
        let end = date.addingTimeInterval(60)
        XCTAssertEqual(reading(timer: end).timerEnd(at: date), end)
        XCTAssertNil(reading(timer: end).timerEnd(at: end))
        XCTAssertNil(reading(timer: end).timerEnd(at: date.addingTimeInterval(-1)))
        XCTAssertNil(reading().timerEnd(at: date))
        for status in [WidgetReading.Status.standby, .offline, .unavailable, .unknown] {
            let value = reading(status: status, timer: end)
            XCTAssertNil(value.timerEnd(at: date))
            XCTAssertEqual(value.timelineDates(from: date), [date, value.expires])
        }
        let lateTimer = reading(timer: date.addingTimeInterval(WidgetReading.lifetime + 60))
        XCTAssertNil(lateTimer.timerEnd(at: lateTimer.expires))
    }

    func testNavigationRoutesAreClosed() {
        XCTAssertEqual(WidgetRoute.controls.url.absoluteString, "drepilot://controls")
        XCTAssertEqual(WidgetRoute.history.url.absoluteString, "drepilot://history")
        for route in ["drepilot://settings", "drepilot://controls?power=on", "https://controls", ""] {
            XCTAssertNil(WidgetRoute(rawValue: route))
        }
    }

    func testStandaloneFanSnapshotAndLegacyHeaterDecoding() throws {
        let heater = reading()
        let legacy = try JSONEncoder().encode(heater)
        let decoded = try JSONDecoder().decode(WidgetReading.self, from: legacy)
        XCTAssertNil(decoded.isFan)
        XCTAssertNil(decoded.fanSpeed)
        XCTAssertEqual(decoded.target, 21)

        let fan = WidgetReading(name: "Office fan", date: date, status: .on,
                                room: nil, mode: "Normal", target: nil, fan: nil,
                                timer: date.addingTimeInterval(60), history: [],
                                isFan: true, fanSpeed: 12)
        let roundTrip = try JSONDecoder().decode(WidgetReading.self, from: JSONEncoder().encode(fan))
        XCTAssertEqual(roundTrip, fan)
        XCTAssertEqual(roundTrip.fanSpeed, 12)
        XCTAssertNil(roundTrip.room)
        XCTAssertTrue(roundTrip.history.isEmpty)
        XCTAssertEqual(roundTrip.timerEnd(at: date), fan.timer)
    }

    func testSaveReadReplacePurgeAndInvalidData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent(WidgetReading.filename)
        XCTAssertNil(WidgetReading.read(from: file))
        let first = reading(timer: date.addingTimeInterval(60))
        try WidgetReading.save(first, to: file)
        XCTAssertEqual(WidgetReading.read(from: file), first)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        // Only the explicitly permitted display fields may cross the extension boundary.
        XCTAssertEqual(Set(json.keys), Set(["name", "date", "status", "room", "mode", "target", "fan", "timer", "history"]))
        let points = try XCTUnwrap(json["history"] as? [[String: Any]])
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(Set(try XCTUnwrap(points.first).keys), Set(["date", "room"]))
        XCTAssertNil(WidgetReading.read(from: file)?.timerSource)
        var timed = first
        timed.timerSource = .mac
        try WidgetReading.save(timed, to: file)
        XCTAssertEqual(WidgetReading.read(from: file), timed)
        let updated = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(Set(updated.keys), Set(json.keys).union(["timerSource"]))
        let replacement = reading(status: .standby, room: nil)
        try WidgetReading.save(replacement, to: file)
        XCTAssertEqual(WidgetReading.read(from: file), replacement)
        // Failed encoding must leave the previous complete file intact.
        XCTAssertThrowsError(try WidgetReading.save(reading(room: .nan), to: file))
        XCTAssertEqual(WidgetReading.read(from: file), replacement)
        try Data("{invalid".utf8).write(to: file)
        XCTAssertNil(WidgetReading.read(from: file))
        try Data("{\"status\":\"on\"}".utf8).write(to: file)
        XCTAssertNil(WidgetReading.read(from: file))
        try WidgetReading.save(nil, to: file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertNil(WidgetReading.read(from: file))
        XCTAssertNoThrow(try WidgetReading.save(nil, to: file))
    }
}
