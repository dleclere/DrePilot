import Foundation
import XCTest
@testable import ThermalCore

final class RedirectTests: XCTestCase {
    private func response(_ req: URLRequest, _ status: Int, _ location: String? = nil, json: Object = [:]) throws -> (Data, HTTPURLResponse) {
        let headers = location.map { ["Location": $0] } ?? [:]
        let http = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(req.url), statusCode: status,
                                                httpVersion: "HTTP/2", headerFields: headers))
        return (try JSONSerialization.data(withJSONObject: json), http)
    }

    func testRegionalRedirectCompletesLoginAsBodylessGet() async throws {
        var requests = [URLRequest]()
        let transport = DreoHTTP { req in
            requests.append(req)
            if requests.count == 1 {
                return try self.response(req, 302, "https://open-api-eu.dreo-tech.com/api/oauth/finish?ticket=sample%2Bticket")
            }
            if requests.count == 2 {
                return try self.response(req, 200, json: ["code": 0, "data": ["access_token": "fixture:EU"]])
            }
            return try self.response(req, 200, json: ["code": 0, "data": []])
        }
        let cloud = Cloud(transport: transport)
        let session = try await cloud.login(email: "example+heater@example.invalid", password: "fixture")
        XCTAssertEqual(session.region, "EU")
        _ = try await cloud.heaters(session)
        XCTAssertEqual(requests.map { $0.httpMethod }, ["POST", "GET", "GET", "GET"])
        XCTAssertEqual(requests.map { $0.url?.host }, [LoginRoute.usHost, LoginRoute.euHost, LoginRoute.euHost, LoginRoute.euHost])
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests.first?.httpBody)) as? Object)
        XCTAssertEqual(body["email"] as? String, "example+heater@example.invalid")
        let next = requests[1]
        XCTAssertEqual(next.url?.query, "ticket=sample%2Bticket")
        XCTAssertNil(next.httpBody)
        XCTAssertNil(next.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(next.value(forHTTPHeaderField: "Cookie"))
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
    }

    func testDirectEuropeAndUntaggedSessionRestore() async throws {
        for token in ["fixture", "fixture:EU", "fixture:NA"] {
            var hosts: [String] = []
            let cloud = Cloud(transport: DreoHTTP { req in
                hosts.append(req.url!.host!)
                if req.httpMethod == "POST" {
                    return try self.response(req, 200, json: ["code": 0, "data": ["access_token": token]])
                }
                return try self.response(req, 200, json: ["code": 0, "data": []])
            })
            let session = try await cloud.login(email: "fixture@example.invalid", password: "sample", route: .europe)
            let restored = try Session(session.raw)
            _ = try await cloud.heaters(restored)
            let region = token.hasSuffix(":NA") ? LoginRoute.usHost : LoginRoute.euHost
            XCTAssertEqual(hosts, [LoginRoute.euHost, region, region])
            XCTAssertEqual(restored.bearer, "fixture")
        }
    }

    func testRejectsUntrustedDestinationsAndPostReplays() async throws {
        let cases: [(Int, String?)] = [
            (302, nil), (302, "http://open-api-eu.dreo-tech.com/api/oauth/login"),
            (302, "https://open-api-us.dreo-tech.com.example.invalid/api/oauth/login"),
            (302, "https://open-api-us.dreo-tech.com@evil.invalid/"),
            (302, "https://user@open-api-eu.dreo-tech.com/"),
            (302, "https://open-api-eu.dreo-tech.com:8443/api/oauth/login"),
            (307, "https://open-api-eu.dreo-tech.com/api/oauth/login"),
            (308, "https://open-api-eu.dreo-tech.com/api/oauth/login")
        ]
        for (status, location) in cases {
            var count = 0
            let cloud = Cloud(transport: DreoHTTP { req in
                count += 1
                return try self.response(req, status, location)
            })
            do {
                _ = try await cloud.login(email: "fixture@example.invalid", password: "sample")
                XCTFail("Expected blocked redirect")
            } catch { XCTAssertEqual(error as? CloudError, .loginRedirect(status)) }
            XCTAssertEqual(count, 1)
        }
    }

    func testRedirectLoopIsBoundedAndDeviceCallsNeverFollowRedirects() async throws {
        var count = 0
        let http = DreoHTTP { req in
            count += 1
            return try self.response(req, 302, "/api/oauth/login")
        }
        do {
            _ = try await Cloud(transport: http).login(email: "fixture@example.invalid", password: "sample")
            XCTFail("Expected loop detection")
        } catch { XCTAssertEqual(error as? CloudError, .loginRedirect(302)) }
        XCTAssertEqual(count, 4)
        for path in ["device/list", "device/state", "device/control"] {
            count = 0
            var req = URLRequest(url: URL(string: "https://open-api-us.dreo-tech.com/api/" + path)!)
            req.httpMethod = path == "device/control" ? "POST" : "GET"
            req.setValue("Bearer fixture", forHTTPHeaderField: "Authorization")
            let (_, status) = try await http.send(req)
            XCTAssertEqual(status, 302)
            XCTAssertEqual(count, 1)
        }
    }

    func testSignInErrorsDoNotExposeResponseContentOrMislabelRedirects() async {
        let cases: [(Int, Int, CloudError)] = [(302, 0, .loginRedirect(302)), (400, 0, .loginStatus(400)),
            (403, 0, .loginStatus(403)), (503, 0, .loginStatus(503)), (200, 100021, .credentials),
            (200, 200011, .loginDeclined(200011)), (429, 0, .limited), (200, 0, .loginData)]
        for (status, code, expected) in cases {
            let cloud = Cloud(transport: DreoHTTP { req in
                try self.response(req, status, json: ["code": code, "msg": "private-response", "data": [:]])
            })
            do {
                _ = try await cloud.login(email: "fixture@example.invalid", password: "sample")
                XCTFail("Expected failure")
            } catch {
                XCTAssertEqual(error as? CloudError, expected)
                XCTAssertFalse(error.localizedDescription.contains("private-response"))
            }
        }
    }
}
