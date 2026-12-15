import Foundation
import XCTest
@testable import ThermalCore
@testable import DrePilot

private final class TestSessions: SessionStore {
    var token: Session?
    var error: Keychain.KeyError?
    var reads = 0
    var saves = 0
    var clears = 0

    func read() throws -> Session? {
        reads += 1
        if let error { throw error }
        return token
    }
    func save(_ session: Session) throws {
        XCTAssertFalse(Thread.isMainThread)
        saves += 1
        if let error { throw error }
        token = session
    }
    func clear() throws { clears += 1; token = nil }
}

/// Fail a precise request, then delegate to the existing synthetic heater.
/// No network, Keychain items, sleep events or user preferences are changed.
private final class UnstableTransport: Transport {
    let fixture = FixtureService()
    var pathFailures: [String: [Int]] = [:]
    var calls: [URLRequest] = []
    var logins: [String: Int] = [:]
    var rejectRenewal = false
    func count(_ path: String) -> Int { calls.filter { $0.url?.path == path }.count }
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        calls.append(request)
        let url = try XCTUnwrap(request.url)
        if let code = pathFailures[url.path]?.first {
            pathFailures[url.path]?.removeFirst()
            if code < 0 { throw URLError(.notConnectedToInternet) }
            if code != 200 { return (Data(), code) }
        }
        if url.path == "/api/oauth/login" {
            let host = try XCTUnwrap(url.host)
            let n = logins[host, default: 0] + 1
            logins[host] = n
            if n > 1 && rejectRenewal { return (Data(), 401) }
            let payload = ["code": 0, "data": ["access_token": "fixture-\(n):EU", "region": "EU"]] as Object
            return (try JSONSerialization.data(withJSONObject: payload), 200)
        }
        return try await fixture.send(request)
    }
}

@MainActor
final class RecoveryTests: XCTestCase {
    private let list = "/api/device/list"
    private let read = "/api/device/state"
    private let write = "/api/device/control"
    private let extra = "/api/user-device/device/state"
    private let match = "/api/v2/user-device/device/list"
    private let login = "/api/oauth/login"
    private let testAddress = "example@example.invalid"

    private func model(_ transport: UnstableTransport, store: TestSessions = TestSessions()) -> Controller {
        Controller(service: Cloud(transport: transport), storage: store,
                   homeAPI: HomeAPI(transport: transport, transmit: transport.fixture.transmit),
                   homeStore: TestSessions(), wait: { _ in })
    }

    private func signIn(_ model: Controller, renew: Bool = false, remember: Bool = false) async {
        await model.login(email: testAddress, password: "fixture", remember: remember, route: .europe, autoRenew: renew)
    }

    func testOfflineLaunchRetriesDiscoveryWithOneKeychainRead() async throws {
        let t = UnstableTransport(), store = TestSessions()
        store.token = try Session("fixture:EU")
        let m = model(t, store: store)
        m.connectionInterrupted()
        await m.restore()
        await m.tick()
        XCTAssertTrue(t.calls.isEmpty)
        XCTAssertTrue(m.signedIn)
        await m.connectionRestored()
        XCTAssertEqual(m.selected?.id, "unit")
        XCTAssertEqual(t.count(list), 1)
        XCTAssertEqual(t.count(read), 1)
        XCTAssertEqual(store.reads, 1)
        XCTAssertFalse(m.failedRead)
        XCTAssertNil(m.notice)
    }

    func testFailedStartupRetriesWithoutANetworkEvent() async {
        let t = UnstableTransport(), m = model(t)
        t.pathFailures[list] = [-1]
        await signIn(m)
        XCTAssertTrue(m.signedIn && m.failedRead)
        XCTAssertNil(m.selected)
        await m.tick()
        XCTAssertEqual(t.count(list), 1)
        await m.tick(now: Date().addingTimeInterval(6))
        XCTAssertEqual(m.selected?.id, "unit")
        XCTAssertEqual(t.count(list), 2)
        XCTAssertNil(m.notice)
        XCTAssertEqual(t.count(login), 1)
    }

    func testWakeInvalidatesReportsAndRestoresBothWithoutCommands() async {
        let t = UnstableTransport(), store = TestSessions(), m = model(t, store: store)
        await signIn(m, remember: true)
        t.fixture.mobile.removeValue(forKey: "timeroff") // Simulate a heater without a native timer.
        await m.connectHome(email: testAddress, password: "fixture")
        XCTAssertNotNil(m.reportedHome)
        m.startMacTimer(30)
        let deadline = m.localEnd
        XCTAssertNotNil(deadline)
        m.connectionInterrupted()
        XCTAssertTrue(m.failedRead)
        XCTAssertFalse(m.available(.power(false)))
        XCTAssertNil(m.currentRoom(at: Date()))
        XCTAssertNil(m.widgetReading(at: Date())?.room)
        XCTAssertNil(m.reportedHome)
        await m.tick()
        XCTAssertEqual(t.count(read), 1)
        await m.connectionRestored()
        XCTAssertNotNil(m.reportedHome)
        XCTAssertNotNil(m.currentRoom(at: Date()))
        XCTAssertEqual(m.localEnd, deadline)
        XCTAssertEqual(t.count(read), 2)
        XCTAssertEqual(t.count(extra), 2)
        XCTAssertEqual(t.count(login), 2)
        XCTAssertEqual(t.count(write), 0)
        XCTAssertEqual(store.reads, 0)
        XCTAssertEqual(store.saves, 1)
    }

    func testMissedTimerIsNotReplayedOnReconnect() async throws {
        let t = UnstableTransport(), m = model(t)
        await signIn(m)
        m.startMacTimer(1)
        let end = try XCTUnwrap(m.localEnd)
        m.connectionInterrupted()
        await m.tick(now: end.addingTimeInterval(61))
        await m.connectionRestored()
        XCTAssertNil(m.localEnd)
        XCTAssertTrue(m.event?.contains("missed") == true)
        XCTAssertEqual(t.count(write), 0)
    }

    func testRateLimitSurvivesReconnectAndManualRefresh() async {
        let t = UnstableTransport(), m = model(t)
        await signIn(m)
        t.pathFailures[read] = [429]
        await m.refresh()
        m.connectionInterrupted()
        await m.connectionRestored()
        await m.refresh()
        XCTAssertEqual(t.count(read), 2)
        XCTAssertTrue(m.failedRead && m.signedIn)
    }

    func testLockedKeychainRecoversButDenialNeverPromptsInLoop() async throws {
        for error in [Keychain.KeyError.temporarilyUnavailable, .denied] {
            let t = UnstableTransport(), store = TestSessions(), m = model(t, store: store)
            store.token = try Session("fixture:EU")
            store.error = error
            await m.restore()
            XCTAssertTrue(m.canRetryKeychain)
            store.error = nil
            await m.connectionRestored()
            if error == .denied {
                XCTAssertFalse(m.signedIn)
                XCTAssertEqual(store.reads, 1)
                await m.restoreSavedSession()
            }
            XCTAssertEqual(store.reads, 2)
            XCTAssertTrue(m.signedIn)
            XCTAssertFalse(m.canRetryKeychain)
            XCTAssertNil(m.warning)
            XCTAssertEqual(store.clears, 0)
        }
    }

    func testOneRejectionOrPermissionDenialDoesNotEraseSession() async {
        let t = UnstableTransport(), store = TestSessions(), m = model(t, store: store)
        await signIn(m, remember: true)
        t.pathFailures[read] = [401, 200, 403]
        await m.refresh()
        XCTAssertTrue(m.signedIn && !m.failedRead)
        await m.refresh()
        XCTAssertTrue(m.signedIn && m.failedRead)
        XCTAssertEqual(store.clears, 0)
        XCTAssertEqual(t.count(login), 1)
        XCTAssertEqual(t.count(read), 4)
    }

    func testOptInRenewsInRegionAndPersistsOnlyReplacementToken() async {
        let t = UnstableTransport(), store = TestSessions(), m = model(t, store: store)
        await signIn(m, renew: true, remember: true)
        t.pathFailures[read] = [401, 401]
        await m.refresh()
        XCTAssertTrue(m.signedIn && m.autoRenewalEnabled)
        XCTAssertEqual(t.logins, ["open-api-eu.dreo-tech.com": 2])
        XCTAssertEqual(t.calls.last?.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-2")
        XCTAssertEqual(store.token?.raw, "fixture-2:EU")
        XCTAssertEqual(store.saves, 2)
        XCTAssertEqual(store.clears, 0)
        XCTAssertEqual(t.count(write), 0)
        m.leave()
        XCTAssertFalse(m.autoRenewalEnabled)
        XCTAssertNil(m.signInHint)
    }

    func testServiceFailureDuringRenewalPreservesSessionAndLimitsLoginRate() async {
        let t = UnstableTransport(), store = TestSessions(), m = model(t, store: store)
        await signIn(m, renew: true, remember: true)
        t.pathFailures[read] = [401, 401, 401, 401]
        t.pathFailures[login] = [503]
        await m.refresh()
        XCTAssertTrue(m.failedRead && m.signedIn)
        m.connectionInterrupted()
        await m.connectionRestored()
        XCTAssertTrue(m.signedIn)
        XCTAssertEqual(store.token?.raw, "fixture-1:EU")
        XCTAssertEqual(store.clears, 0)
        XCTAssertEqual(t.count(login), 2)
        XCTAssertEqual(t.count(write), 0)
    }

    func testChangingNetworkWhileReadingDropsStaleReplyAndPollsNewRoute() async {
        let t = UnstableTransport(), m = model(t)
        await signIn(m)
        t.fixture.holdRead = {
            m.connectionInterrupted()
            await m.connectionRestored()
        }
        await m.refresh()
        let timeout = Date().addingTimeInterval(2)
        while (m.failedRead || m.inUse) && Date() < timeout { await Task.yield() }
        XCTAssertFalse(m.failedRead)
        XCTAssertEqual(t.count(read), 3)
        XCTAssertEqual(t.count(login), 1)
        XCTAssertEqual(t.count(write), 0)
    }

    func testExplicitOptOutDoesNotAttemptAnotherLogin() async {
        let t = UnstableTransport(), m = model(t)
        await signIn(m, renew: true)
        m.disableRenewal()
        t.pathFailures[read] = [401, 401]
        await m.refresh()
        XCTAssertFalse(m.signedIn)
        XCTAssertNil(m.reported)
        XCTAssertEqual(t.count(login), 1)
        XCTAssertEqual(t.count(write), 0)
    }

    func testFailedRenewalCannotLoopOrSaveAuthorizationMaterial() async {
        let t = UnstableTransport(), store = TestSessions(), m = model(t, store: store)
        await signIn(m, renew: true, remember: true)
        t.rejectRenewal = true
        t.pathFailures[read] = [401, 401]
        await m.refresh()
        await m.tick()
        await m.connectionRestored()
        XCTAssertFalse(m.signedIn || m.autoRenewalEnabled)
        XCTAssertEqual(t.count(login), 2)
        XCTAssertEqual(m.signInHint?.route, .europe)
        XCTAssertEqual(m.signInHint?.email, testAddress)
        XCTAssertEqual(m.signInHint?.remember, true)
        XCTAssertEqual(m.signInHint?.device, "unit")
        XCTAssertNil(store.token)
        XCTAssertEqual(store.saves, 1)
        XCTAssertEqual(t.count(write), 0)
    }

    func testFailedKeychainUpdateKeepsCurrentSessionAndPreviousItem() async {
        let t = UnstableTransport(), store = TestSessions(), m = model(t, store: store)
        await signIn(m, renew: true, remember: true)
        store.error = .denied
        t.pathFailures[read] = [401, 401]
        await m.refresh()
        XCTAssertTrue(m.signedIn && !m.failedRead)
        XCTAssertEqual(store.clears, 0)
        XCTAssertEqual(store.token?.raw, "fixture-1:EU")
        XCTAssertEqual(t.calls.last?.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-2")
        XCTAssertNotNil(m.warning)
    }

    func testHomeRenewalRematchesHeaterAndCannotRenewPrimaryAccount() async {
        let t = UnstableTransport(), m = model(t)
        await signIn(m)
        await m.connectHome(email: testAddress, password: "fixture", autoRenew: true)
        t.pathFailures[extra] = [401, 401]
        await m.refresh()
        XCTAssertEqual(t.count(match), 2)
        XCTAssertEqual(t.logins["app-api-eu.dreo-tech.com"], 2)
        XCTAssertEqual(t.logins["open-api-eu.dreo-tech.com"], 1)
        XCTAssertTrue(m.signedIn && m.linked)
        XCTAssertNotNil(m.reportedHome)
        m.disableRenewal()
        t.pathFailures[extra] = [401, 401]
        await m.refresh()
        XCTAssertTrue(m.signedIn && !m.linked)
        XCTAssertNil(m.reportedHome)
        XCTAssertEqual(t.count(login), 3)
        XCTAssertEqual(t.count(write), 0)
    }

    func testSavedHomeCanRetryMatchAfterTransientFailure() async throws {
        let t = UnstableTransport(), m = model(t)
        await signIn(m)
        t.pathFailures[match] = [503]
        await m.connectHome(savedToken: try Session("fixture-home:EU"))
        XCTAssertFalse(m.linked)
        m.connectionInterrupted()
        await m.connectionRestored()
        XCTAssertTrue(m.linked)
        XCTAssertEqual(t.count(match), 2)
        XCTAssertEqual(t.count(login), 1)
    }

    func testWriteRejectionOnlyRunsReadsAndNeverResends() async {
        let t = UnstableTransport(), m = model(t)
        await signIn(m, renew: true)
        t.pathFailures[write] = [401]
        t.pathFailures[read] = [401, 401]
        await m.send(.power(false), for: "unit")
        XCTAssertTrue(m.signedIn && !m.syncing)
        XCTAssertTrue(m.reported?.on == true)
        XCTAssertEqual(t.count(login), 2)
        XCTAssertEqual(t.count(write), 1)
        XCTAssertEqual(m.notice, CloudError.notConfirmed.errorDescription)
    }

    func testRouteChangeDuringPowerOnPreflightPreventsDispatch() async {
        let t = UnstableTransport(), m = model(t)
        t.fixture.state["power_switch"] = false
        await signIn(m)
        t.fixture.holdRead = {
            m.connectionInterrupted()
            await m.connectionRestored()
        }
        await m.send(.power(true), for: "unit")
        await m.tick()
        XCTAssertEqual(t.count(write), 0)
        XCTAssertEqual(m.reported?.on, false)
        XCTAssertTrue(m.signedIn)
    }
}
