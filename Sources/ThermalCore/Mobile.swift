// Optional Dreo Home support based on pydreo-community 1.14.0 (MIT).
// The separate account must list the exact heater chosen in the Open API.
import Foundation

public enum HomeAction: Equatable {
    case fan(Int), offset(Int), window(Bool), timer(Int)
    public static let minutes = 1...719

    func fields(now: Date) -> Object {
        switch self {
        case .fan(let v): return ["coollevel": v]
        case .offset(let v): return ["tempoffset": v]
        case .window(let v): return ["winopenon": v]
        case .timer(let v): return ["timeroff": ["du": v, "ts": Int(now.timeIntervalSince1970)]]
        }
    }
}

// A list entry may have an empty controlsConf. A negative capability overrides
// state (some devices still return placeholder values for disabled features).
// A positive flag alone never supplies a missing reading or a command value.
struct HomeProfile: Equatable {
    let model: String
    let disabled: Set<String>
    let speedRange: ClosedRange<Int>?
    let timerMinutes: ClosedRange<Int>

    init(device: Heater, configuration: Object = [:]) {
        model = device.model.uppercased()
        speedRange = device.speedRange
        let heater = configuration["hshConfig"] as? Object ?? [:]
        func denied(_ key: String) -> Bool {
            [heater, configuration].contains { config in
                guard let value = config[key] else { return false }
                return flag(value) != true
            }
        }
        var excluded = Set<String>()
        if denied("isSupportFanLevel") || denied("showFanTab") {
            excluded.insert("coollevel")
        }
        if denied("isSupportTempOffset") { excluded.insert("tempoffset") }
        if denied("isSupportWindowOpen") || denied("isSupportOpenWindow") { excluded.insert("winopenon") }
        if denied("isSupportTimer") || denied("isSupportTimerOff") { excluded.insert("timeroff") }
        if denied("isSupportPtc") { excluded.insert("ptcon") }
        // Follow a shorter advertised timer without extending the app's existing limit.
        let timer = (heater["timer"] ?? configuration["timer"]) as? Object
        if let hour = number(timer?["maxHour"]).flatMap(Int.init(exactly:)), (0...23).contains(hour) {
            timerMinutes = 1...min(HomeAction.minutes.upperBound, hour * 60 + 59)
        } else {
            timerMinutes = HomeAction.minutes
        }
        disabled = excluded
    }
}

public struct HomeState {
    public let id: String
    public let time: Date
    let values: Object
    let profile: HomeProfile?

    init(id: String, values: Object, profile: HomeProfile? = nil, time: Date = Date()) {
        self.id = id
        self.values = values.filter { profile?.disabled.contains($0.key) != true }
        self.profile = profile
        self.time = time
    }
    public func matches(_ device: Heater) -> Bool {
        !device.isFan && device.id == id && (profile == nil || profile?.model == device.model.uppercased())
    }
    private func int(_ key: String) -> Int? { number(values[key]).flatMap(Int.init(exactly:)) }
    private func timer(_ key: String) -> Int? {
        guard let item = values[key] as? Object, let n = number(item["du"]).flatMap(Int.init(exactly:)),
              (0...1440).contains(n) else { return nil }
        return n
    }
    public var online: Bool { flag(values["connected"]) == true }
    public var power: Bool? { flag(values["poweron"]) }
    public var offset: Int? { int("tempoffset").flatMap { (-4...4).contains($0) ? $0 : nil } }
    public var fan: Int? {
        guard let speed = Heater.speed(values["coollevel"]),
              profile?.speedRange?.contains(speed) != false else { return nil }
        return speed
    }
    public var hasFan: Bool { fan != nil }
    public var fanRange: ClosedRange<Int>? {
        guard let fan else { return nil }
        if let range = profile?.speedRange { return range }
        // The three F buttons belong to the coolair protocol. A combination
        // heater can report e.g. speed 5 without specifying its highest speed.
        guard fan <= 3, int("mode") == nil else { return nil }
        return 1...3
    }
    public var window: Bool? { flag(values["winopenon"]) }
    public var detected: Bool? { flag(values["winopened"]) }
    public var element: Bool? { flag(values["ptcon"]) }
    private var fanMode: Bool {
        if let name = string(values["mode"])?.lowercased(), ["coolair", "fan_only", "fan"].contains(name) { return true }
        return int("mode") == 2 && (values["coolmode"] != nil || values["htamode"] != nil)
    }
    // Eco can remain powered on while its thermostat has paused the element.
    public var heating: Bool {
        online && power == true && element == true && !fanMode &&
            (values["cooldown"] == nil || cooldown == 0) && (values["wrong"] == nil || fault == 0)
    }
    public var schedule: Bool? { flag(values["scheon"]) }
    public var cooldown: Int? { int("cooldown") }
    public var fault: Int? { int("wrong") }
    public var signal: Int? { int("wifi_rssi") }
    public var latency: Int? { int("network_latency") }
    public var mcu: String? { string(values["mcu_firmware_version"]) }
    public var module: String? { string(values["module_firmware_version"]) }
    public var timerOff: Int? { timer("timeroff") }
    public var timerMinutes: ClosedRange<Int> { profile?.timerMinutes ?? HomeAction.minutes }
    public var timerOn: Int? { timer("timeron") }
    public var offDate: Date? {
        guard let minutes = timerOff, minutes > 0, let map = values["timeroff"] as? Object,
              let ts = number(map["ts"]), (1_000_000_000...5_000_000_000).contains(ts) else { return nil }
        return Date(timeIntervalSince1970: ts + 60 * Double(minutes))
    }

    public func permits(_ action: HomeAction, reading: Reading, now: Date = Date()) -> Bool {
        guard matches(reading.device), online, reading.online, !reading.locked,
              values["childlockon"] == nil || flag(values["childlockon"]) == false,
              let power, power == reading.on,
              (0...45).contains(now.timeIntervalSince(reading.time)),
              (0...45).contains(now.timeIntervalSince(time)) else { return false }
        switch action {
        case .offset(let v): return offset != nil && v != offset && (-4...4).contains(v)
        case .window(let v): return window != nil && v != window
        case .fan(let v):
            return power && reading.fanOnly && fanMode && fanRange?.contains(v) == true && v != fan
        case .timer(let v):
            guard let current = timerOff else { return false }
            return power && (v == 0 ? current > 0 : current == 0 && timerMinutes.contains(v))
        }
    }

    public func confirms(_ action: HomeAction) -> Bool {
        guard online else { return false }
        switch action {
        case .offset(let v): return offset == v
        case .window(let v): return window == v
        case .fan(let v): return fan == v && power == true && fanMode
        case .timer(let v): return timerOff == v
        }
    }

    public static func simulated(_ reading: Reading, previous: HomeState? = nil, change: HomeAction? = nil) -> HomeState {
        var values: Object = (previous?.matches(reading.device) == true ? previous?.values : nil) ?? [
            "connected": true, "tempoffset": 0, "winopenon": true, "winopened": 0,
            "coollevel": 1, "timeroff": ["du": 0], "timeron": ["du": 0], "scheon": false,
            "cooldown": 0, "wrong": 0, "wifi_rssi": -48, "network_latency": 52]
        if let change { values.merge(change.fields(now: Date())) { _, new in new } }
        values["childlockon"] = reading.locked
        values["poweron"] = reading.on
        values["mode"] = reading.fanOnly ? "coolair" : reading.eco ? "eco" : "hotair"
        values["ptcon"] = reading.on == true && !reading.fanOnly
        if reading.on == false { values["timeroff"] = ["du": 0] }
        return HomeState(id: reading.device.id, values: values, profile: HomeProfile(device: reading.device))
    }
}

public struct HomeLink {
    let id: String
    let token: Session
    let profile: HomeProfile
}

extension HTTPS: Transport {
    func send(_ request: URLRequest) async throws -> (Data, Int) {
        let (data, response) = try await load(request)
        return (data, response.statusCode)
    }
}

public struct HomeAPI {
    let transport: Transport
    let transmit: (URL, String) async throws -> Void
    public init() { self.init(transport: HTTPS(), transmit: Self.socket) }
    init(transport: Transport, transmit: @escaping (URL, String) async throws -> Void) {
        self.transport = transport
        self.transmit = transmit
    }
    private static func host(_ region: String) -> String { region == "EU" ? "eu" : "us" }
    private static var timestamp: String { String(Int(Date().timeIntervalSince1970 * 1000)) }

    private func request(_ path: String, region: String, session: Session? = nil,
                         query: [String:String] = [:], body: Object? = nil) async throws -> Object {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "app-api-" + Self.host(region) + ".dreo-tech.com"
        parts.path = "/api/" + path
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } +
            [URLQueryItem(name: "timestamp", value: Self.timestamp)]
        guard let url = parts.url else { throw CloudError.badData }
        var req = URLRequest(url: url)
        req.setValue("dreo/2.8.2", forHTTPHeaderField: "ua")
        req.setValue("en", forHTTPHeaderField: "lang")
        req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        req.setValue("okhttp/4.9.1", forHTTPHeaderField: "User-Agent")
        if let session { req.setValue("Bearer " + session.bearer, forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let result: (Data, Int)
        do { result = try await transport.send(req) } catch { throw CloudError.network }
        let (data, status) = result
        if status == 403 && session != nil { throw CloudError.rejected(403) }
        if status == 401 || status == 403 { throw session == nil ? CloudError.credentials : CloudError.session }
        if status == 429 { throw CloudError.limited }
        guard status == 200 else { throw session == nil ? CloudError.loginStatus(status) : CloudError.unavailable }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? Object,
              let code = obj["code"] as? Int else { throw CloudError.badData }
        if code == 429 { throw CloudError.limited }
        if code == 403 && session != nil { throw CloudError.rejected(403) }
        if code == 401 || code == 403 || code == 100021 { throw session == nil ? CloudError.credentials : CloudError.session }
        guard code == 0 else { throw session == nil ? CloudError.loginDeclined(code) : CloudError.rejected(code) }
        guard let payload = obj["data"] as? Object else { throw CloudError.badData }
        return payload
    }

    public func login(email: String, password: String, region: String) async throws -> Session {
        guard ["EU", "US", "NA"].contains(region), !email.isEmpty, !password.isEmpty else { throw CloudError.credentials }
        return try await renew(RenewalLogin(email: email, password: password, route: region == "EU" ? .europe : .automatic))
    }

    public func renew(_ login: RenewalLogin) async throws -> Session {
        let region = login.route == .europe ? "EU" : "US"
        var body = CommunityRegistration.fields
        body.merge(["email": login.email, "password": login.digest, "grant_type": "email-password", "encrypt": "ciphertext",
                    "scope": "all", "acceptLanguage": "en"]) { _, new in new }
        let result = try await request("oauth/login", region: region, body: body)
        guard let value = result["access_token"] as? String, let reported = result["region"] as? String,
              ["EU", "US", "NA"].contains(reported), Self.host(region) == Self.host(reported) else { throw CloudError.loginData }
        let session = try Session(value.contains(":") ? value : value + ":" + reported)
        guard Self.host(session.region) == Self.host(region) else { throw CloudError.loginData }
        return session
    }

    public func match(_ device: Heater, session: Session) async throws -> HomeLink {
        guard !device.isFan, device.model.uppercased() != "DREO",
              !device.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CloudError.incompatible }
        let result = try await request("v2/user-device/device/list", region: session.region, session: session,
            query: ["acceptLanguage": "en", "method": "devices", "pageNo": "1", "pageSize": "100"])
        guard let list = result["list"] as? [Object] else { throw CloudError.badData }
        let serialKeys = ["sn", "deviceSn", "devicesn"]
        let entries = list.filter { entry in serialKeys.contains { string(entry[$0]) == device.id } }
        guard entries.count == 1, let entry = entries.first,
              serialKeys.allSatisfy({ entry[$0] == nil || string(entry[$0]) == device.id }),
              let model = string(entry["model"] ?? entry["deviceModel"]), model.uppercased() == device.model.uppercased(),
              entry["deviceModel"] == nil || string(entry["deviceModel"])?.uppercased() == device.model.uppercased()
        else { throw CloudError.incompatible }
        let profile = HomeProfile(device: device, configuration: entry["controlsConf"] as? Object ?? [:])
        return HomeLink(id: device.id, token: session, profile: profile)
    }

    public func read(_ link: HomeLink) async throws -> HomeState {
        let data = try await request("user-device/device/state", region: link.token.region,
                                     session: link.token, query: ["deviceSn": link.id])
        guard let mixed = data["mixed"] as? Object else { throw CloudError.badData }
        // One missing or malformed optional field must not discard unrelated readings.
        let values = mixed.compactMapValues { ($0 as? Object)?["state"] }
        guard flag(values["connected"]) != nil else { throw CloudError.badData }
        for key in ["deviceSn","devicesn","sn"] {
            for value in [data[key], values[key]].compactMap({ $0 }) {
                guard string(value) == link.id else { throw CloudError.changed }
            }
        }
        for key in ["model", "deviceModel"] {
            for value in [data[key], values[key]].compactMap({ $0 }) {
                guard string(value)?.uppercased() == link.profile.model else { throw CloudError.changed }
            }
        }
        return HomeState(id: link.id, values: values, profile: link.profile)
    }

    public func send(_ action: HomeAction, link: HomeLink, state: HomeState, reading: Reading) async throws {
        let now = Date()
        guard state.id == link.id, state.profile == link.profile,
              state.permits(action, reading: reading, now: now) else { throw CloudError.changed }
        var url = URLComponents()
        url.scheme = "wss"
        url.host = "wsb-" + Self.host(link.token.region) + ".dreo-tech.com"
        url.path = "/websocket"
        url.queryItems = [.init(name: "accessToken", value: link.token.bearer), .init(name: "timestamp", value: Self.timestamp)]
        let message: Object = ["devicesn": link.id, "method": "control", "params": action.fields(now: now),
                               "timestamp": Self.timestamp]
        guard let endpoint = url.url, let text = String(data: try JSONSerialization.data(withJSONObject: message), encoding: .utf8)
        else { throw CloudError.badData }
        do { try await transmit(endpoint, text) } catch { throw CloudError.notConfirmed }
    }

    // One user action, one frame. Only a subsequent REST snapshot confirms success.
    private static func socket(_ url: URL, _ payload: String) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 8
        let session = URLSession(configuration: config, delegate: HTTPS(), delegateQueue: nil)
        let socket = session.webSocketTask(with: url)
        let timeout = Task {
            try await Task.sleep(nanoseconds: 10_000_000_000)
            socket.cancel()
        }
        defer {
            timeout.cancel()
            socket.cancel(with: .normalClosure, reason: nil)
            session.invalidateAndCancel()
        }
        socket.resume()
        try await socket.send(.string(payload))
        try await Task.sleep(nanoseconds: 450_000_000)
    }
}
