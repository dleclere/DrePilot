import Foundation
import XCTest
@testable import ThermalCore

final class ExternalSensorTests: XCTestCase {
    func testSelectedFileAllowsRepeatReadsAndRespectsAnEditedSource() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let picked = dir.appendingPathComponent("room probe.json")
        let other = dir.appendingPathComponent("other.json")
        try Data("19.5".utf8).write(to: picked)
        try Data("21.5".utf8).write(to: other)
        let selected = try ExternalSensor(source: picked.absoluteString, pickedFile: picked)
        let first = try await selected.read()
        XCTAssertEqual(first, 19.5)
        try Data("20.0".utf8).write(to: picked)
        let second = try await selected.read()
        XCTAssertEqual(second, 20)
        let edited = try ExternalSensor(source: other.absoluteString, pickedFile: picked)
        let changed = try await edited.read()
        XCTAssertEqual(changed, 21.5)
        XCTAssertThrowsError(try ExternalSensor(source: picked.absoluteString, token: "fixture", pickedFile: picked))
    }

    func testSimpleTemperatureDefaultsToCelsiusAndAcceptsFahrenheit() throws {
        XCTAssertEqual(try ExternalSensor.decode(Data(#"{"temperature":21.5}"#.utf8)), 21.5, accuracy: 0.0001)
        XCTAssertEqual(try ExternalSensor.decode(Data(#"{"temperature":68,"unit":"F"}"#.utf8)), 20, accuracy: 0.0001)
    }

    func testHomeAssistantStateUsesAttributesAndConvertsFahrenheit() throws {
        let json = #"{"entity_id":"sensor.outdoor","state":"50","attributes":{"unit_of_measurement":"°F","last_updated":"2026-12-14T10:00:00Z"}}"#
        let now = ISO8601DateFormatter().date(from: "2026-12-14T10:05:00Z")!
        XCTAssertEqual(try ExternalSensor.decode(Data(json.utf8), now: now), 10, accuracy: 0.0001)
    }

    func testTimestampCanBeEpochMillisecondsAndStaleValuesFail() throws {
        let now = Date(timeIntervalSince1970: 1_797_264_000)
        let current = now.timeIntervalSince1970 * 1000
        let fresh = Data(#"{"temperature":18,"timestamp":\#(current)}"#.utf8)
        XCTAssertEqual(try ExternalSensor.decode(fresh, now: now), 18, accuracy: 0.0001)

        let stale = Data(#"{"temperature":18,"timestamp":\#(current - 16 * 60 * 1000)}"#.utf8)
        XCTAssertThrowsError(try ExternalSensor.decode(stale, now: now)) { error in
            XCTAssertEqual(error as? ExternalSensorError, .staleData)
        }
    }

    func testPlainTextTemperatureIsAccepted() throws {
        XCTAssertEqual(try ExternalSensor.decode(Data(" 19.25\n".utf8)), 19.25, accuracy: 0.0001)
    }

    func testMalformedBooleanUnknownUnitAndOutOfRangeAreRejected() {
        for json in [
            #"{"temperature":true}"#,
            #"{"temperature":18,"unit":"kelvin"}"#,
            #"{"temperature":101}"#,
            #"{"temperature":"not a number"}"#
        ] {
            XCTAssertThrowsError(try ExternalSensor.decode(Data(json.utf8)))
        }
    }

    func testInvalidSourcesAndUnsafeTokenAreRejectedWithoutEchoingInput() {
        for (source, token) in [
            ("ftp://example.invalid/sensor", ""),
            ("http://example.invalid/sensor", ""),
            ("https://user:password@example.invalid/sensor", ""),
            ("https://example.invalid/sensor", "secret\r\nInjected: value"),
            ("/tmp/sensor.json", "fixture-token")
        ] {
            XCTAssertThrowsError(try ExternalSensor(source: source, token: token)) { error in
                XCTAssertFalse(String(describing: error).contains("secret"))
                XCTAssertFalse(String(describing: error).contains("password"))
            }
        }
        XCTAssertNoThrow(try ExternalSensor(source: "http://127.0.0.1:8123/api/states/sensor.temperature",
                                            token: "fixture-token"))
        XCTAssertNoThrow(try ExternalSensor(source: "https://example.invalid/sensor", token: "fixture-token"))
    }
}
