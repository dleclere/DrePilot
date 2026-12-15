import XCTest
import Foundation
@testable import ThermalCore

final class CloudTests: XCTestCase {
    /// An in-memory transport. Tests only use synthetic fixtures and never contact the service.
    private final class FixtureTransport: Transport {
        private let lock = NSLock()
        private var queued: [(Data, Int)]
        private var recorded: [URLRequest] = []

        init(_ responses: [(Object, Int)]) {
            queued = responses.map { (try! JSONSerialization.data(withJSONObject: $0.0), $0.1) }
        }

        func send(_ request: URLRequest) async throws -> (Data, Int) {
            return takeResponse(for: request)
        }

        private func takeResponse(for request: URLRequest) -> (Data, Int) {
            lock.lock(); defer { lock.unlock() }
            recorded.append(request)
            guard !queued.isEmpty else { return (Data(), 500) }
            return queued.removeFirst()
        }

        var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return recorded }
    }

    private func fixtureDevice(_ config: Object = [:]) -> Heater {
        Heater(["deviceSn": "fixture-serial", "deviceType": "heater", "deviceModel": "DR-HSH006S",
                "deviceName": "Fixture", "config": config])!
    }

    private var config: Object {
        ["heater_entity_config": [
            "hvac_modes": ["heat"], "preset_modes": ["eco", "h2", "fan_only"],
            "temperature_unit": "celsius", "temperature_range": [5, 35],
            "hvac_mode_relate_map": [
                "eco": ["controls": [["directive_name": "mode", "directive_value": "eco"]]],
                "h2": ["controls": [["directive_name": "mode", "directive_value": "heat"],
                       ["directive_name": "htalevel", "directive_value": 2]]],
                "fan_only": ["controls": [["directive_name": "mode", "directive_value": "fan_only"]]]
            ]
        ], "toggle_entity_config": [
            "osc": ["field": "oscillate", "labelName": "Oscillation", "operableWhenOff": false]
        ]]
    }

    func testLoginRequestShapeUsesSyntheticCredentials() async throws {
        let transport = FixtureTransport([(["code": 0, "data": ["access_token": "fixture-token:EU"]], 200)])
        let session = try await Cloud(transport: transport).login(email: "fixture@example.invalid", password: "fixture-password")
        XCTAssertEqual(session.region, "EU")
        let request = try XCTUnwrap(transport.requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.host, "open-api-us.dreo-tech.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "UA"), "openapi/1.0.0")
        let body = try XCTUnwrap(request.httpBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? Object)
        XCTAssertEqual(Set(object.keys), Set(["client_id", "client_secret", "grant_type", "scope", "email", "password"]))
        XCTAssertEqual(object["grant_type"] as? String, "openapi")
        XCTAssertEqual(object["scope"] as? String, "all")
        XCTAssertEqual(object["email"] as? String, "fixture@example.invalid")
        XCTAssertNotEqual(object["password"] as? String, "fixture-password")
    }

    func testEURegionRoutesAuthorizedListToEUAndFiltersDeduplicatesAndOrders() async throws {
        let transport = FixtureTransport([(["code": 0, "data": ["devices": [
            ["deviceSn": "z", "deviceType": "heater", "model": "DR-HSH006S", "name": "Zulu"],
            ["deviceSn": "x", "deviceType": "fan", "model": "DR-HSH006S", "name": "Skip"],
            ["deviceSn": "a", "deviceType": "heater", "model": "DR-HSH006S", "name": "Alpha"],
            ["deviceSn": "a", "deviceType": "heater", "model": "DR-HSH006S", "name": "Duplicate"],
            ["deviceSn": "bad", "deviceType": "space_heater", "model": "Unknown", "name": "Not known"],
            ["deviceSn": "atom", "deviceType": "heater", "model": "DR-HSH006S", "name": "Atom" ]
        ]]], 200)])
        let heaters = try await Cloud(transport: transport).heaters(Session("fixture:eu"))
        XCTAssertEqual(heaters.map(\.id), ["a", "atom", "z"])
        XCTAssertEqual(transport.requests.first?.url?.host, "open-api-eu.dreo-tech.com")
        XCTAssertTrue(transport.requests.first?.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        XCTAssertEqual(URLComponents(url: try XCTUnwrap(transport.requests.first?.url), resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "pydreover" })?.value, "1.0.0")
    }

    func testRetiredListFallsBackToV2AndMalformedListFails() async throws {
        let fallback = FixtureTransport([(["code": 0, "data": NSNull()], 404), (["code": 0, "data": []], 200)])
        let fallbackHeaters = try await Cloud(transport: fallback).heaters(Session("fixture:US"))
        XCTAssertTrue(fallbackHeaters.isEmpty)
        XCTAssertEqual(fallback.requests.count, 2)
        XCTAssertTrue(URLComponents(url: try XCTUnwrap(fallback.requests[1].url), resolvingAgainstBaseURL: false)?
            .queryItems?.contains(where: { $0.name == "dreover" && $0.value == "1.0.0" }) == true)
        do {
            _ = try await Cloud(transport: FixtureTransport([(["code": 0, "data": "unexpected"], 200)]))
                .heaters(Session("fixture"))
            XCTFail("Expected malformed list to fail")
        } catch { XCTAssertEqual(error as? CloudError, .badData) }
    }

    func testStateParsingAndDesiredChanges() throws {
        let device = fixtureDevice(config)
        let reading = try Reading(["state": ["connected": true, "power_switch": true, "mode": "eco",
                                               "temperature": 21.5, "ecolevel": 20,
                                               "oscillate": "off"]], device: device,
                                  time: Date(timeIntervalSince1970: 1_000))
        XCTAssertTrue(reading.online); XCTAssertEqual(reading.on, true)
        XCTAssertEqual(reading.modeID, "eco"); XCTAssertEqual(reading.target, 20)
        XCTAssertEqual(reading.room ?? -1, 21.5, accuracy: 0.001)
        XCTAssertTrue(reading.canSetTarget)
        let powerOff = try reading.change(.power(false), now: Date(timeIntervalSince1970: 1_010))
        XCTAssertEqual(powerOff.fields["power_switch"] as? Bool, false)
        let target = try reading.change(.target(22), now: Date(timeIntervalSince1970: 1_010))
        XCTAssertEqual(target.fields["ecolevel"] as? Int, 22)
        let mode = try reading.change(.mode("h2"), now: Date(timeIntervalSince1970: 1_010))
        XCTAssertEqual(mode.fields["mode"] as? String, "heat")
        XCTAssertEqual(mode.fields["htalevel"] as? Int, 2)
        XCTAssertFalse(target.confirmed(by: reading))
    }

    func testReadbackMatchesModeMappingAndStaleOrLockedChangesFail() throws {
        let device = fixtureDevice(config)
        let now = Date(timeIntervalSince1970: 2_000)
        let mapped = try Reading(["connected": 1, "power_switch": 1, "hvacmode": "heat", "mode": "heat", "htalevel": 2,
                                  "ecolevel": 20], device: device, time: now)
        XCTAssertEqual(mapped.modeID, "h2")
        XCTAssertTrue(try mapped.change(.mode("eco"), now: now.addingTimeInterval(1)).confirmed(by:
            Reading(["connected": true, "power_switch": true, "mode": "eco"], device: device, time: now)))
        let locked = try Reading(["connected": true, "power_switch": true, "mode": "eco", "childlock_switch": true],
                                 device: device, time: now)
        XCTAssertThrowsError(try locked.change(.power(true), now: now)) { XCTAssertEqual($0 as? CloudError, .incompatible) }
        XCTAssertNoThrow(try locked.change(.power(false), now: now))
        XCTAssertThrowsError(try mapped.change(.power(false), now: now.addingTimeInterval(46))) {
            XCTAssertEqual($0 as? CloudError, .changed)
        }
    }

    func testFahrenheitBoundsAreConvertedAndEnforced() throws {
        var fahrenheitConfig = config
        var climate = fahrenheitConfig["heater_entity_config"] as! Object
        climate["temperature_unit"] = "fahrenheit"
        climate["temperature_range"] = [41, 95]
        fahrenheitConfig["heater_entity_config"] = climate
        let device = fixtureDevice(fahrenheitConfig)
        let reading = try Reading(["connected": true, "power_switch": true, "mode": "eco",
                                   "temperature": 68, "ecolevel": 68], device: device)
        XCTAssertEqual(reading.room ?? -1, 20, accuracy: 0.001)
        XCTAssertEqual(reading.limits, 5...35)
        XCTAssertEqual(reading.target, 20)
        XCTAssertThrowsError(try reading.change(.target(4))) { XCTAssertEqual($0 as? CloudError, .incompatible) }
        XCTAssertThrowsError(try reading.change(.target(36))) { XCTAssertEqual($0 as? CloudError, .incompatible) }
        XCTAssertEqual(try reading.change(.target(21)).fields["ecolevel"] as? Int, 70)
    }

    func testCloudErrorsAndRejectedWrites() async throws {
        let fixtures: [((Object, Int), CloudError)] = [
            ((["code": 0, "data": NSNull()], 401), .session),
            ((["code": 0, "data": NSNull()], 429), .limited),
            ((["code": 0, "data": NSNull()], 503), .unavailable),
            ((["code": 429, "data": NSNull()], 200), .limited),
            ((["code": 17, "data": NSNull()], 200), .rejected(17)),
            ((["wrong": true], 200), .badData)
        ]
        for (response, expected) in fixtures {
            do { _ = try await Cloud(transport: FixtureTransport([response])).heaters(Session("fixture")); XCTFail("Expected \(expected)") }
            catch { XCTAssertEqual(error as? CloudError, expected) }
        }

        let device = fixtureDevice(config)
        let reading = try Reading(["connected": true, "power_switch": false, "mode": "eco"], device: device)
        let change = try reading.change(.power(true))
        let rejected = Cloud(transport: FixtureTransport([(["code": 0, "data": ["accepted": false]], 200)]))
        do { try await rejected.write(change, to: device, session: Session("fixture")); XCTFail("Expected unconfirmed write") }
        catch { XCTAssertEqual(error as? CloudError, .notConfirmed) }
        let mismatched = Heater(["deviceSn": "other", "deviceType": "heater", "model": "DR-HSH006S"])!
        do { try await Cloud(transport: FixtureTransport([])).write(change, to: mismatched, session: Session("fixture")); XCTFail("Expected identity guard") }
        catch { XCTAssertEqual(error as? CloudError, .changed) }
    }
}
